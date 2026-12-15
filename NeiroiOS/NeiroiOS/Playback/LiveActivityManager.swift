import ActivityKit
import Foundation
import UIKit

/// Manages the real-time Dynamic Island & Lock Screen `ActivityKit` Live Activity for Neiro,
/// syncing cover art thumbnails (< 2.5 KB), bilingual live lyrics, playback state, and theme accent.
@MainActor
final class LiveActivityManager {
    private var activityID: String?
    private var lastSignature: String = ""
    private var cachedThumbVideoID: String?
    private var cachedThumbData: Data?
    private var thumbnailTask: Task<Void, Never>?
    private var lastSyncAt: Date = .distantPast

    func sync(
        song: QueueItem?,
        isPlaying: Bool,
        position: TimeInterval,
        duration: TimeInterval,
        liveLyric: String?,
        translation: String?,
        accent: UIColor
    ) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        guard let song else {
            endAll()
            return
        }

        if activityID == nil {
            activityID = Activity<NeiroNowPlayingAttributes>.activities.first(where: { $0.activityState == .active })?.id
        }

        // Kick off compact thumbnail compression whenever the active song changes.
        if cachedThumbVideoID != song.videoID {
            cachedThumbVideoID = song.videoID
            cachedThumbData = nil
            prepareThumbnail(for: song, isPlaying: isPlaying, position: position, duration: duration, liveLyric: liveLyric, translation: translation, accent: accent)
        }

        let rgb = Self.extractRGB(accent)
        let lyricKey = liveLyric ?? ""
        let transKey = translation ?? ""
        let thumbKey = cachedThumbData == nil ? "0" : "1"
        let signature = "\(song.videoID)|\(isPlaying)|\(lyricKey)|\(transKey)|\(thumbKey)|\(Int(rgb.r * 100))|\(Int(rgb.g * 100))|\(Int(rgb.b * 100))"

        // Skip redundant updates if core state is unchanged and we updated recently.
        if signature == lastSignature, Date().timeIntervalSince(lastSyncAt) < 12, activityID != nil {
            return
        }
        lastSignature = signature
        lastSyncAt = .now

        let state = NeiroNowPlayingAttributes.ContentState(
            videoID: song.videoID,
            title: song.title,
            artist: song.artist,
            liveLyric: liveLyric,
            translation: translation,
            isPlaying: isPlaying,
            elapsed: max(0, position),
            duration: max(0, duration),
            updatedAt: .now,
            accentR: rgb.r,
            accentG: rgb.g,
            accentB: rgb.b,
            thumbnailJPEG: cachedThumbData
        )

        let staleDate = isPlaying && duration > position
            ? Date().addingTimeInterval(max(15, duration - position + 10))
            : Date().addingTimeInterval(300)
        let content = ActivityContent(state: state, staleDate: staleDate)

        if let currentID = activityID,
           Activity<NeiroNowPlayingAttributes>.activities.contains(where: { $0.id == currentID && $0.activityState == .active }) {
            Task {
                await Self.updateActivity(id: currentID, content: content)
            }
        } else if isPlaying {
            let staleIDs = Activity<NeiroNowPlayingAttributes>.activities.map(\.id)
            if !staleIDs.isEmpty {
                Task { await Self.endActivities(ids: staleIDs) }
            }
            let attributes = NeiroNowPlayingAttributes(sessionID: UUID().uuidString)
            if let started = try? Activity.request(attributes: attributes, content: content, pushType: nil) {
                activityID = started.id
            }
        }
    }

    func endAll() {
        thumbnailTask?.cancel()
        thumbnailTask = nil
        lastSignature = ""
        activityID = nil
        let ids = Activity<NeiroNowPlayingAttributes>.activities.map(\.id)
        guard !ids.isEmpty else { return }
        Task {
            await Self.endActivities(ids: ids)
        }
    }

    nonisolated private static func updateActivity(
        id: String,
        content: ActivityContent<NeiroNowPlayingAttributes.ContentState>
    ) async {
        if let match = Activity<NeiroNowPlayingAttributes>.activities.first(where: { $0.id == id }) {
            await match.update(content)
        }
    }

    nonisolated private static func endActivities(ids: [String]) async {
        let idSet = Set(ids)
        for item in Activity<NeiroNowPlayingAttributes>.activities where idSet.contains(item.id) {
            await item.end(nil, dismissalPolicy: .immediate)
        }
    }

    private func prepareThumbnail(
        for song: QueueItem,
        isPlaying: Bool,
        position: TimeInterval,
        duration: TimeInterval,
        liveLyric: String?,
        translation: String?,
        accent: UIColor
    ) {
        thumbnailTask?.cancel()
        guard let url = song.smallArtworkURL ?? song.artworkURL else { return }
        let targetID = song.videoID
        thumbnailTask = Task { [weak self] in
            guard let uiImage = await ArtworkImageCache.shared.image(for: url, pixels: 160),
                  !Task.isCancelled else { return }
            let compressed = await Task.detached(priority: .utility) {
                Self.compressThumbnail(uiImage)
            }.value
            guard !Task.isCancelled, let self, self.cachedThumbVideoID == targetID else { return }
            self.cachedThumbData = compressed
            self.lastSignature = "" // Force update with artwork attached
            self.sync(
                song: song,
                isPlaying: isPlaying,
                position: position,
                duration: duration,
                liveLyric: liveLyric,
                translation: translation,
                accent: accent
            )
        }
    }

    /// Downscales artwork to a tiny 48×48 JPEG strictly under 2.4 KB so ActivityKit's 4 KB IPC payload
    /// limit is never exceeded even with long bilingual lyric strings.
    nonisolated private static func compressThumbnail(_ image: UIImage) -> Data? {
        let size = CGSize(width: 48, height: 48)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let small = renderer.image { _ in
            let aspect = image.size.width / max(image.size.height, 1)
            let drawRect: CGRect
            if aspect > 1 {
                let w = size.height * aspect
                drawRect = CGRect(x: (size.width - w) / 2, y: 0, width: w, height: size.height)
            } else {
                let h = size.width / max(aspect, 0.01)
                drawRect = CGRect(x: 0, y: (size.height - h) / 2, width: size.width, height: h)
            }
            image.draw(in: drawRect)
        }
        for quality in [0.46, 0.32, 0.20] {
            if let data = small.jpegData(compressionQuality: quality), data.count <= 2400 {
                return data
            }
        }
        return nil
    }

    private static func extractRGB(_ color: UIColor) -> (r: Double, g: Double, b: Double) {
        let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var r: CGFloat = 0.98, g: CGFloat = 0.14, b: CGFloat = 0.24, a: CGFloat = 1
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b))
    }
}
