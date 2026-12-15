import Foundation
import ImageIO
import Synchronization

extension URL {
    /// The picture here at most `maxPixels` across, whatever size and kind it came as, decoded now: for
    /// `Covers`, Now Playing and the widgets. YouTube answers a missing picture with a grey placeholder and a 404:
    /// not a cover.
    nonisolated func coverImage(maxPixels: Int) async -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceShouldCacheImmediately: true,
                       kCGImageSourceThumbnailMaxPixelSize: maxPixels] as CFDictionary
        guard let (data, response) = try? await URLSession.shared.data(from: self),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}

/// Every cover `ArtworkView` shows, decoded once, off the main thread. Handed to SwiftUI as a JPEG (as
/// `AsyncImage` does), a cover was decoded on the main thread each time it was drawn at a new size: while the
/// window resized into full screen, every cover on screen again, stalling it 0.3 s at a time.
enum Covers {
    /// The largest any view asks for (Now Playing's `artwork(size: 1200)`); smaller pictures keep their size.
    private static let maxPixels = 1200
    // NSCache is thread-safe; it also lets covers go when memory runs short.
    nonisolated(unsafe) private static let cache: NSCache<NSURL, CGImage> = {
        let cache = NSCache<NSURL, CGImage>()
        cache.totalCostLimit = 96 << 20
        return cache
    }()
    /// Covers on their way, so the views showing the same one (the bar, the window's wash, a video card's two
    /// layers) share one download and decode.
    private static let loading = Mutex<[URL: Task<CGImage?, Never>]>([:])

    static func cached(_ url: URL) -> CGImage? { cache.object(forKey: url as NSURL) }

    static func image(for url: URL) async -> CGImage? {
        if let image = cached(url) { return image }
        let task = loading.withLock { loading in
            if let task = loading[url] { return task }
            let task = Task { await load(url) }
            loading[url] = task
            return task
        }
        return await task.value
    }

    private static func load(_ url: URL) async -> CGImage? {
        let image = await url.coverImage(maxPixels: maxPixels)
        if let image { cache.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height) }
        loading.withLock { $0[url] = nil }
        return image
    }
}
