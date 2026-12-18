import AVFoundation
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
    private(set) var activeItems: [String: QueueItem] = [:]
    private(set) var failedMessages: [String: String] = [:]
    private(set) var failedItems: [String: QueueItem] = [:]

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let indexURL: URL
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var taskTokens: [String: UUID] = [:]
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
        failedItems[videoID] = nil
        activeItems[videoID] = item
        activeProgress[videoID] = 0.02

        let fileName = "\(videoID).m4a"
        let destination = directory.appendingPathComponent(fileName)
        let token = UUID()
        // Use a unique `.mp4` temporary filename so AVURLAsset/AVAssetExportSession recognizes the
        // container format and concurrent cancel/restart cycles never clobber each other's temp file.
        let tempURL = directory.appendingPathComponent("\(videoID)-\(token.uuidString).mp4")
        let exportURL = directory.appendingPathComponent("\(videoID)-\(token.uuidString).export.m4a")
        taskTokens[videoID] = token

        tasks[videoID] = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.taskTokens[videoID] == token {
                    self.taskTokens[videoID] = nil
                    self.tasks[videoID] = nil
                    self.activeProgress[videoID] = nil
                    self.activeItems[videoID] = nil
                }
            }
            do {
                try? FileManager.default.removeItem(at: tempURL)
                try? FileManager.default.removeItem(at: exportURL)
                let stream = try await ytm.downloadAudio(videoID: videoID, to: tempURL) { [weak self] fraction in
                    Task { @MainActor [weak self] in
                        guard let self, self.taskTokens[videoID] == token else { return }
                        self.activeProgress[videoID] = min(max(fraction, 0.02), 0.99)
                    }
                }
                guard !Task.isCancelled, self.taskTokens[videoID] == token else {
                    try? FileManager.default.removeItem(at: tempURL)
                    return
                }
                let knownDuration = stream.duration ?? item.duration
                // Export via passthrough trimmed to the true duration so YouTube's fragmented MP4
                // header + fragment double-duration issue doesn't produce a 2x silent tail offline.
                let defragmented = await Self.defragmentAudio(from: tempURL, to: exportURL, duration: knownDuration)
                guard !Task.isCancelled, self.taskTokens[videoID] == token else {
                    try? FileManager.default.removeItem(at: tempURL)
                    try? FileManager.default.removeItem(at: exportURL)
                    return
                }
                try? FileManager.default.removeItem(at: destination)
                if defragmented {
                    try FileManager.default.moveItem(at: exportURL, to: destination)
                    try? FileManager.default.removeItem(at: tempURL)
                } else {
                    try? FileManager.default.removeItem(at: exportURL)
                    try FileManager.default.moveItem(at: tempURL, to: destination)
                }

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
                try? FileManager.default.removeItem(at: exportURL)
                if !Task.isCancelled, self.taskTokens[videoID] == token {
                    failedMessages[videoID] = error.localizedDescription
                    failedItems[videoID] = item
                }
            }
        }
    }

    func downloadAll(_ tracks: [Track]) {
        for track in tracks where !isDownloaded(track.videoID) && !isDownloading(track.videoID) {
            download(track)
        }
    }

    func retryDownload(_ videoID: String) {
        guard let item = failedItems[videoID] else { return }
        download(item)
    }

    func dismissFailed(_ videoID: String) {
        failedMessages[videoID] = nil
        failedItems[videoID] = nil
    }

    func cancelDownload(_ videoID: String) {
        taskTokens[videoID] = nil
        tasks[videoID]?.cancel()
        tasks[videoID] = nil
        activeProgress[videoID] = nil
        activeItems[videoID] = nil
    }

    func removeDownload(_ videoID: String) {
        cancelDownload(videoID)
        dismissFailed(videoID)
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
        failedMessages = [:]
        failedItems = [:]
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

    nonisolated private static func defragmentAudio(
        from source: URL,
        to destination: URL,
        duration: TimeInterval?
    ) async -> Bool {
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            return false
        }
        session.shouldOptimizeForNetworkUse = true
        if let duration, duration > 0 {
            session.timeRange = CMTimeRange(
                start: .zero,
                duration: CMTime(seconds: duration, preferredTimescale: 1000)
            )
        }
        do {
            try await session.export(to: destination, as: .m4a)
            return FileManager.default.fileExists(atPath: destination.path)
        } catch {
            return false
        }
    }
}
