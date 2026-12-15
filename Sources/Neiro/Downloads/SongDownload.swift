import AVFoundation
import YTMKit

/// One song's download: YouTube's file fetched a chunk at a time, then exported to `.m4a` as it is
/// (passthrough: not re-encoded, and AVFoundation writes it defragmented) with its title, artist,
/// album, cover and, if asked, lyrics; filed as `<folder>/<Artist>/<Album or Singles>/<Title>.m4a`.
struct SongDownload: Sendable {
    let song: DownloadedSong
    /// The folder's artist: an album's songs go under the album's, so they stay together.
    let albumArtist: String
    let folder: URL
    let lyrics: Bool
    var lyricsPreference: LyricsPreference = .automatic

    /// The song, downloaded: its file, size and loudness filled in.
    @concurrent
    func run(client: YTMClient, progress: @Sendable (Double) -> Void) async throws -> DownloadedSong {
        let fileManager = FileManager.default
        let work = fileManager.temporaryDirectory.appending(path: "neiro-download-\(UUID().uuidString)")
        try fileManager.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: work) }   // the fetched file, and the export if it wasn't moved
        async let cover = Self.cover(song.artworkURL)
        async let words = Self.lyrics(for: song, client: client, if: lyrics, preferring: lyricsPreference)
        let fetched = work.appending(path: "fetched.mp4")
        let stream = try await client.downloadAudio(videoID: song.videoID, to: fetched,
                                                    progress: progress)
        let exported = work.appending(path: "song.m4a")
        let duration = stream.duration ?? song.duration
        try await Self.export(fetched, to: exported, duration: duration,
                              metadata: metadata(cover: await cover, lyrics: await words))
        var done = song
        done.file = try place(exported)
        done.size = Int64(try done.file?.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        done.duration = duration
        done.loudnessDb = stream.loudnessDb
        return done
    }

    /// Where a song is filed.
    static func destination(in folder: URL, artist: String, album: String?, title: String) -> URL {
        folder.appending(path: safeName(artist), directoryHint: .isDirectory)
            .appending(path: safeName(album ?? "Singles"), directoryHint: .isDirectory)
            .appending(path: safeName(title) + ".m4a", directoryHint: .notDirectory)
    }

    /// A name the file system takes: no "/" or ":" (Finder shows ":" as "/"), no control characters,
    /// no leading dot (that hides it), at most 200 bytes (APFS allows 255); "Unknown" if nothing's left.
    static func safeName(_ name: String) -> String {
        var safe = name.replacing(#/[\/:]/#, with: "_").replacing(#/\p{Cc}+/#, with: " ")
            .trimmingCharacters(in: .whitespaces)
        while safe.hasPrefix(".") { safe.removeFirst() }
        while safe.utf8.count > 200 { safe.removeLast() }
        safe = safe.trimmingCharacters(in: .whitespaces)
        return safe.isEmpty ? "Unknown" : safe
    }

    /// Moves the export into place; beside, not over, another song of the same name. An earlier
    /// copy of this very song goes to the Trash.
    private func place(_ file: URL) throws -> URL {
        let fileManager = FileManager.default
        var destination = Self.destination(in: folder, artist: albumArtist, album: song.album, title: song.title)
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
            destination = destination.deletingLastPathComponent()
                .appending(path: Self.safeName("\(song.title) (\(song.videoID))") + ".m4a")
            try? fileManager.trashItem(at: destination, resultingItemURL: nil)
        }
        try fileManager.moveItem(at: file, to: destination)
        return destination
    }

    private func metadata(cover: (data: Data, type: String)?, lyrics: String?) -> [AVMetadataItem] {
        var items = [Self.item(.iTunesMetadataSongName, song.title as NSString),
                     Self.item(.iTunesMetadataArtist, song.artist as NSString),
                     Self.item(.iTunesMetadataAlbumArtist, albumArtist as NSString)]
        if let album = song.album { items.append(Self.item(.iTunesMetadataAlbum, album as NSString)) }
        if let cover { items.append(Self.item(.iTunesMetadataCoverArt, cover.data as NSData, dataType: cover.type)) }
        if let lyrics { items.append(Self.item(.iTunesMetadataLyrics, lyrics as NSString)) }
        return items
    }

    private static func item(_ identifier: AVMetadataIdentifier, _ value: any NSCopying & NSObjectProtocol,
                             dataType: String? = nil) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value
        if let dataType { item.dataType = dataType }
        return item
    }

    /// Passthrough: the AAC as YouTube encoded it, in a plain (defragmented) `.m4a`.
    private static func export(_ source: URL, to destination: URL, duration: Double?,
                               metadata: [AVMetadataItem]) async throws {
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: source),
                                                 presetName: AVAssetExportPresetPassthrough) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: source])
        }
        session.metadata = metadata
        session.shouldOptimizeForNetworkUse = true   // the index up front: it opens without a seek to the end
        // YouTube's header states the whole length besides its fragments, and AVFoundation counts both
        // (see `Player.load`): keep just the real length.
        if let duration {
            session.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 1000))
        }
        try await session.export(to: destination, as: .m4a)
    }

    /// The cover at 1200 px, else as the list gave it: JPEG or PNG, with its metadata type.
    private static func cover(_ url: URL?) async -> (data: Data, type: String)? {
        guard let url else { return nil }
        for candidate in [url.artwork(size: 1200), url] {
            guard let (data, response) = try? await URLSession.shared.data(from: candidate),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            if data.starts(with: [0xFF, 0xD8]) { return (data, kCMMetadataBaseDataType_JPEG as String) }
            if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return (data, kCMMetadataBaseDataType_PNG as String) }
        }
        return nil
    }

    /// Song lyrics from the configured provider order (NetEase, QQ Music, LRCLib, YouTube Music);
    /// nil when unavailable or not requested.
    private static func lyrics(
        for song: DownloadedSong,
        client: YTMClient,
        if wanted: Bool,
        preferring preference: LyricsPreference
    ) async -> String? {
        guard wanted,
              let lyrics = try? await client.lyrics(
                  browseID: { try? await client.watchNext(videoID: song.videoID).lyricsID },
                  title: song.title,
                  artist: song.artist,
                  album: song.album,
                  duration: song.duration,
                  preferring: preference
              ) else { return nil }
        return lyrics.lines.map(\.text).joined(separator: "\n")
    }
}
