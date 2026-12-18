import Foundation
import Observation
import YTMKit

/// Library › Downloads: songs, albums and playlists kept on this Mac to play without a connection.
/// The index (Application Support/Neiro/downloads.json) says what's where. Two songs download at a
/// time; a removed download's files go to the Trash, never straight out.
@MainActor @Observable
final class Downloads {
    private(set) var index = DownloadIndex() { didSet { save() } }
    /// Songs queued (0) or downloading, by video id: the share fetched.
    private(set) var progress: [String: Double] = [:]
    /// Why the last download failed, for an alert.
    var problem: String?

    /// For `.alert(isPresented:)`: dismissing the alert clears the problem.
    var showsProblem: Bool {
        get { problem != nil }
        set { if !newValue { problem = nil } }
    }

    static let defaultFolder = URL.musicDirectory.appending(path: "Neiro", directoryHint: .isDirectory)
    private static let limit = 2
    nonisolated private static let indexURL = URL.applicationSupportDirectory.appending(path: "Neiro/downloads.json")
    /// Index writes, in order, off the main thread.
    nonisolated private static let saving = DispatchQueue(label: "neiro.downloads", qos: .utility)

    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var running: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var runningTokens: [String: UUID] = [:]
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var refreshed = false

    // MARK: - What's here

    /// Downloaded or on its way.
    func contains(_ videoID: String) -> Bool { index.songs[videoID] != nil }

    func contains(item id: String) -> Bool { index.items.contains { $0.id == id } }

    /// Bytes on disk.
    func size(of item: DownloadItem) -> Int64 {
        item.videoIDs.reduce(0) { $0 + (index.songs[$1]?.size ?? 0) }
    }

    /// The share downloaded, while any of the item's songs are queued or downloading; nil otherwise.
    func progress(of item: DownloadItem) -> Double? {
        guard item.videoIDs.contains(where: { progress[$0] != nil }) else { return nil }
        let shares = item.videoIDs.map { progress[$0] ?? (index.songs[$0]?.file == nil ? 0 : 1) }
        return shares.reduce(0, +) / Double(shares.count)
    }

    /// The item's songs, in order, to play.
    func queueItems(_ item: DownloadItem) -> [QueueItem] {
        item.videoIDs.compactMap { index.songs[$0] }.map { song in
            QueueItem(videoID: song.videoID, title: song.title, artist: song.artist,
                      albumID: item.kind == .album ? item.id : nil, artworkURL: song.artworkURL,
                      duration: song.duration)
        }
    }

    func files(_ item: DownloadItem) -> [URL] { item.videoIDs.compactMap { index.songs[$0]?.file } }

    /// A downloaded song's file, to play offline. One deleted in Finder is forgotten.
    func localStream(_ videoID: String) -> ResolvedStream? {
        guard let song = index.songs[videoID], let file = song.file else { return nil }
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
            index.removeSong(videoID)
            return nil
        }
        return .local(file, duration: song.duration, loudnessDb: song.loudnessDb)
    }

    // MARK: - Downloading

    /// A song on its own: a row of its own.
    func download(_ track: Track) {
        guard !contains(track.videoID) else { return }
        index.items.insert(DownloadItem(id: track.videoID, kind: .song, title: track.title,
                                        subtitle: track.artists.map(\.name).joined(separator: ", "),
                                        artworkURL: track.thumbnails.url(atLeast: 120), videoIDs: [track.videoID]),
                           at: 0)
        enqueue([track])
    }

    /// An album or a playlist, whole: one row listing `tracks`, the ones not here yet queued.
    func download(_ item: DownloadItem, tracks: [Track]) {
        guard !contains(item: item.id) else { return }
        var item = item
        item.videoIDs = Self.unique(tracks.map(\.videoID))
        index.items.insert(item, at: 0)
        enqueue(tracks)
    }

    private func enqueue(_ tracks: [Track]) {
        var songs = index.songs, progress = self.progress
        for track in tracks where songs[track.videoID] == nil {
            songs[track.videoID] = DownloadedSong(track)
            queue.append(track.videoID)
            progress[track.videoID] = 0
        }
        index.songs = songs
        self.progress = progress
        pump()
    }

    /// Starts queued songs while fewer than two are downloading.
    private func pump() {
        while running.count < Self.limit, !queue.isEmpty {
            let id = queue.removeFirst()
            guard let song = index.songs[id], song.file == nil else {
                progress[id] = nil
                continue
            }
            let lyricsPref = UserDefaults.standard.string(forKey: "lyricsSource")
                .flatMap(LyricsPreference.init) ?? .automatic
            let job = SongDownload(
                song: song,
                albumArtist: albumArtist(of: song),
                folder: folder,
                lyrics: savesLyrics,
                lyricsPreference: lyricsPref
            )
            let began = Date.now
            let token = UUID()
            runningTokens[id] = token
            running[id] = Task {
                do {
                    let done = try await job.run(client: ytm) { share in
                        Task { @MainActor in self.advance(id, token: token, to: share) }
                    }
                    let took = Date.now.timeIntervalSince(began)
                    devLog(String(format: "downloaded %@ in %.1fs, ", loggedSong(song.title, id), took)
                           + (done.size ?? 0).formatted(.byteCount(style: .file)))
                    self.finished(done, token: token)
                } catch {
                    self.failed(id, token: token, error)
                }
            }
        }
    }

    private func advance(_ id: String, token: UUID, to share: Double) {
        guard runningTokens[id] == token, let old = progress[id] else { return }   // done, failed or replaced meanwhile
        progress[id] = max(old, share)
    }

    private func finished(_ song: DownloadedSong, token: UUID) {
        guard runningTokens[song.videoID] == token else {
            if let file = song.file { Self.trash([file]) }
            return
        }
        runningTokens[song.videoID] = nil
        running[song.videoID] = nil
        progress[song.videoID] = nil
        if index.songs[song.videoID] != nil {
            index.songs[song.videoID] = song
        } else if let file = song.file {
            Self.trash([file])   // removed while it downloaded
        }
        pump()
    }

    private func failed(_ id: String, token: UUID, _ error: any Error) {
        guard runningTokens[id] == token else { return }
        runningTokens[id] = nil
        running[id] = nil
        progress[id] = nil
        defer { pump() }
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        devLog("download of \(loggedSong(index.songs[id]?.title, id)) failed: \(error)")
        if problem == nil, let song = index.songs[id] {
            problem = "“\(song.title)” couldn't download. \(error.localizedDescription)"
        }
        // Offline, say: it stays listed, and downloads at the next launch. Otherwise it can't be had.
        if !(error is URLError) { index.removeSong(id) }
    }

    // MARK: - Removing

    /// A row: its songs go to the Trash, but for those another row holds too.
    func remove(_ item: DownloadItem) {
        index.items.removeAll { $0.id == item.id }
        let held = Set(index.items.flatMap(\.videoIDs))
        discard(item.videoIDs.filter { !held.contains($0) })
    }

    /// A song, from whichever rows hold it (the song menu's Remove Download).
    func remove(videoID: String) { discard([videoID]) }

    func removeAll() {
        for task in running.values { task.cancel() }
        running = [:]
        runningTokens = [:]
        queue = []
        progress = [:]
        Self.trash(index.songs.values.compactMap(\.file))
        index = DownloadIndex()
    }

    private func discard(_ ids: [String]) {
        var index = self.index, files: [URL] = []
        for id in ids {
            runningTokens[id] = nil
            running.removeValue(forKey: id)?.cancel()
            queue.removeAll { $0 == id }
            progress[id] = nil
            if let file = index.songs[id]?.file { files.append(file) }
            index.removeSong(id)
        }
        self.index = index
        Self.trash(files)
        pump()
    }

    /// Moved to the Trash, off the main thread; never deleted outright.
    nonisolated private static func trash(_ files: [URL]) {
        guard !files.isEmpty else { return }
        Task.detached(priority: .utility) {
            for file in files { try? FileManager.default.trashItem(at: file, resultingItemURL: nil) }
        }
    }

    // MARK: - Launch

    /// Reads the index, forgetting files deleted in Finder, and carries on with whatever was still
    /// downloading when Neiro quit. Once, at launch.
    func load() async {
        guard !loaded else { return }
        loaded = true
        index = await Self.readIndex()
        let pending = Self.unique(index.items.flatMap(\.videoIDs).filter { index.songs[$0]?.file == nil })
        queue += pending
        for id in pending { progress[id] = 0 }
        pump()
    }

    @concurrent nonisolated private static func readIndex() async -> DownloadIndex {
        var index = DownloadIndex.read(from: indexURL)
        index.dropMissingFiles()
        return index
    }

    /// Settings › Downloads › Keep downloaded playlists up to date: songs added to a downloaded
    /// playlist since download too. Once, at launch, after signing in (for private playlists).
    func refreshPlaylists() async {
        guard !refreshed, UserDefaults.standard.object(forKey: "keepPlaylistsDownloaded") as? Bool ?? true else {
            return
        }
        refreshed = true
        for item in index.items where item.kind == .playlist {
            guard let tracks = try? await Self.tracks(of: item.id),
                  let at = index.items.firstIndex(where: { $0.id == item.id }) else { continue }
            let had = Set(index.items[at].videoIDs)
            let added = tracks.filter { !had.contains($0.videoID) }
            guard !added.isEmpty else { continue }
            index.items[at].videoIDs = Self.unique(index.items[at].videoIDs + added.map(\.videoID))
            enqueue(added)
            devLog("downloads: \(added.count) new in \(item.id)")   // its ID, not its name
        }
    }

    /// A playlist's songs, every page, as its page loads them.
    private static func tracks(of browseID: String) async throws -> [Track] {
        let first = try await ytm.collection(browseID)
        var tracks = first.tracks, token = first.continuation
        for _ in 0..<50 {
            guard let next = token else { break }
            let more = try await ytm.collection(continuation: next)
            tracks += more.tracks
            token = more.continuation
        }
        return tracks
    }

    // MARK: - Settings › Downloads

    private var folder: URL {
        UserDefaults.standard.string(forKey: "downloadFolder").map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? Self.defaultFolder
    }

    private var savesLyrics: Bool { UserDefaults.standard.object(forKey: "downloadLyrics") as? Bool ?? true }

    /// An album's songs are filed under the album's artist, so they stay together.
    private func albumArtist(of song: DownloadedSong) -> String {
        let album = index.items.first { $0.kind == .album && $0.videoIDs.contains(song.videoID) }
        return album.map(\.subtitle).flatMap { $0.isEmpty ? nil : $0 } ?? song.artist
    }

    private func save() {
        let index = self.index, url = Self.indexURL
        Self.saving.async { try? index.write(to: url) }
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }
}
