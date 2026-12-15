import Foundation
import Observation
import YTMKit

/// Persisted metadata for an offline downloaded track stored inside the app's sandbox.
struct DownloadedTrack: Codable, Identifiable, Hashable, Sendable {
    var id: String { item.videoID }
    let item: QueueItem
    let fileName: String
    let fileSize: Int64
    let duration: TimeInterval?
    let loudnessDb: Double?
    let downloadedAt: Date
}

/// Manages offline `.m4a` audio downloads via `YTMClient.downloadAudio`, persistent disk metadata,
/// live progress tracking, and instant offline `ResolvedStream.local(...)` lookup for `PlayerEngine`.
@MainActor @Observable
final class DownloadStore {
    let ytm: YTMClient

    private(set) var downloads: [DownloadedTrack] = []
    private(set) var activeProgress: [String: Double] = [:]
    private(set) var failedMessages: [String: String] = [:]

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let indexURL: URL
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var byVideoID: [String: DownloadedTrack] = [:]

    var totalBytes: Int64 {
        downloads.reduce(0) { $0 + $1.fileSize }
    }

    var formattedTotalSize: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }

    init(ytm: YTMClient) {
        self.ytm = ytm
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        var dir = docs.appendingPathComponent("NeiroDownloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        self.directory = dir
        self.indexURL = dir.appendingPathComponent("index.json")
        loadIndex()
    }

    func isDownloaded(_ videoID: String) -> Bool {
        guard let record = byVideoID[videoID] else { return false }
        return FileManager.default.fileExists(atPath: fileURL(for: record).path)
    }

    func isDownloading(_ videoID: String) -> Bool {
        activeProgress[videoID] != nil
    }

    func localStream(for videoID: String) -> ResolvedStream? {
        guard let record = byVideoID[videoID] else { return nil }
        let url = fileURL(for: record)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return ResolvedStream.local(url, duration: record.duration ?? record.item.duration, loudnessDb: record.loudnessDb)
    }

    func download(_ track: Track) {
        download(QueueItem(track))
    }

    func download(_ item: QueueItem) {
        let videoID = item.videoID
        guard !isDownloaded(videoID), tasks[videoID] == nil else { return }
        failedMessages[videoID] = nil
        activeProgress[videoID] = 0.02

        let fileName = "\(videoID).m4a"
        let destination = directory.appendingPathComponent(fileName)
        let tempURL = directory.appendingPathComponent("\(videoID).part")

        tasks[videoID] = Task { [weak self] in
            guard let self else { return }
            defer {
                self.tasks[videoID] = nil
                self.activeProgress[videoID] = nil
            }
            do {
                try? FileManager.default.removeItem(at: tempURL)
                let stream = try await ytm.downloadAudio(videoID: videoID, to: tempURL) { [weak self] fraction in
                    Task { @MainActor [weak self] in
                        self?.activeProgress[videoID] = min(max(fraction, 0.02), 0.99)
                    }
                }
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: tempURL)
                    return
                }
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: tempURL, to: destination)

                let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path)
                let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? stream.contentLength ?? 0
                let record = DownloadedTrack(
                    item: item,
                    fileName: fileName,
                    fileSize: fileSize,
                    duration: stream.duration ?? item.duration,
                    loudnessDb: stream.loudnessDb,
                    downloadedAt: .now
                )
                downloads.removeAll { $0.id == videoID }
                downloads.insert(record, at: 0)
                byVideoID[videoID] = record
                saveIndex()

                // Warm high-res cover to persistent disk cache so offline playback displays crisp art.
                await ArtworkImageCache.shared.preload(url: item.artworkURL, pixels: 1080)
            } catch {
                try? FileManager.default.removeItem(at: tempURL)
                if !Task.isCancelled {
                    failedMessages[videoID] = error.localizedDescription
                }
            }
        }
    }

    func downloadAll(_ tracks: [Track]) {
        for track in tracks where !isDownloaded(track.videoID) && !isDownloading(track.videoID) {
            download(track)
        }
    }

    func cancelDownload(_ videoID: String) {
        tasks[videoID]?.cancel()
        tasks[videoID] = nil
        activeProgress[videoID] = nil
    }

    func removeDownload(_ videoID: String) {
        cancelDownload(videoID)
        if let record = byVideoID.removeValue(forKey: videoID) {
            try? FileManager.default.removeItem(at: fileURL(for: record))
        }
        downloads.removeAll { $0.id == videoID }
        saveIndex()
    }

    func removeAllDownloads() {
        for id in Array(tasks.keys) {
            cancelDownload(id)
        }
        for record in downloads {
            try? FileManager.default.removeItem(at: fileURL(for: record))
        }
        downloads = []
        byVideoID = [:]
        saveIndex()
    }

    private func fileURL(for record: DownloadedTrack) -> URL {
        directory.appendingPathComponent(record.fileName)
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([DownloadedTrack].self, from: data) else {
            return
        }
        let valid = decoded.filter { FileManager.default.fileExists(atPath: fileURL(for: $0).path) }
        downloads = valid
        byVideoID = Dictionary(uniqueKeysWithValues: valid.map { ($0.id, $0) })
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(downloads) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}
