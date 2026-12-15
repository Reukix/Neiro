import Foundation
import ImageIO
import SwiftUI
import UIKit

extension URL {
    /// Rewrites YouTube Music / Google CDN thumbnail URLs (`=w60-h60`, `=s60`, `i.ytimg.com`) to a
    /// crisp 3x-Retina pixel size using fast zero-regex scanning safe for 120 Hz scroll evaluation.
    func upgradedArtworkURL(pixels: Int) -> URL {
        if host == "i.ytimg.com", pathComponents.count == 4, pathComponents[1] == "vi" {
            let target = pixels > 480 ? "maxresdefault.jpg" : "hqdefault.jpg"
            return URL(string: "https://i.ytimg.com/vi/\(pathComponents[2])/\(target)") ?? self
        }
        let raw = absoluteString
        if let eqIdx = raw.lastIndex(of: "=") {
            let suffix = raw[eqIdx...]
            if suffix.hasPrefix("=w"), let hIdx = suffix.range(of: "-h") {
                var end = hIdx.upperBound
                while end < raw.endIndex, raw[end].isASCII, raw[end].isNumber {
                    end = raw.index(after: end)
                }
                if end > hIdx.upperBound {
                    var rewritten = String(raw[..<eqIdx])
                    rewritten.append("=w\(pixels)-h\(pixels)")
                    rewritten.append(contentsOf: raw[end...])
                    return URL(string: rewritten) ?? self
                }
            } else if suffix.hasPrefix("=s") {
                var end = raw.index(eqIdx, offsetBy: 2)
                let digitsStart = end
                while end < raw.endIndex, raw[end].isASCII, raw[end].isNumber {
                    end = raw.index(after: end)
                }
                if end > digitsStart {
                    var rewritten = String(raw[..<eqIdx])
                    rewritten.append("=s\(pixels)")
                    rewritten.append(contentsOf: raw[end...])
                    return URL(string: rewritten) ?? self
                }
            }
        }
        return self
    }
}

/// Thread-safe decoded `UIImage` cache with off-main-thread downsampling and in-flight deduplication,
/// eliminating `AsyncImage` flicker and low-resolution scaling blur.
actor ArtworkImageCache {
    static let shared = ArtworkImageCache()

    nonisolated(unsafe) private static let memoryCache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 240
        cache.totalCostLimit = 80 << 20
        return cache
    }()

    private var inFlight: [URL: Task<UIImage?, Never>] = [:]

    nonisolated static func cachedImage(for url: URL) -> UIImage? {
        memoryCache.object(forKey: url as NSURL)
    }

    func image(for rawURL: URL, pixels: Int) async -> UIImage? {
        let upgraded = rawURL.upgradedArtworkURL(pixels: pixels)
        if let hit = Self.cachedImage(for: upgraded) {
            return hit
        }
        if let existing = inFlight[upgraded] {
            return await existing.value
        }

        let task = Task<UIImage?, Never> {
            var fetched = await Self.fetchAndDecode(upgraded, maxPixels: pixels)
            if fetched == nil && upgraded != rawURL {
                fetched = await Self.fetchAndDecode(rawURL, maxPixels: pixels)
            }
            if let fetched {
                let cost = Int(fetched.size.width * fetched.size.height * fetched.scale * fetched.scale * 4)
                Self.memoryCache.setObject(fetched, forKey: upgraded as NSURL, cost: cost)
            }
            return fetched
        }
        inFlight[upgraded] = task
        let result = await task.value
        inFlight[upgraded] = nil
        return result
    }

    private static func fetchAndDecode(_ url: URL, maxPixels: Int) async -> UIImage? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.cachePolicy = .returnCacheDataElseLoad
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        let decoded: UIImage
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            decoded = UIImage(cgImage: cgImage)
        } else if let fallback = UIImage(data: data) {
            decoded = fallback
        } else {
            return nil
        }
        // Pre-decompress into a GPU-ready bitmap off the main thread to eliminate scroll-in hitches.
        return await decoded.byPreparingForDisplay() ?? decoded
    }
}

/// High-resolution cached album/artist artwork view with automatic URL upscaling for 3x Retina screens.
struct ArtworkView: View {
    let url: URL?
    var cornerRadius: CGFloat = 8
    var isCircular = false
    /// Target pixel size requested from YouTube Music's CDN (defaults to 480px for crisp Retina cards/rows).
    var pixelSize: Int = 480

    @State private var loadedImage: UIImage?
    @State private var loadedKey: URL?

    var body: some View {
        let upgraded = url?.upgradedArtworkURL(pixels: pixelSize)
        let displayed = (loadedKey == upgraded ? loadedImage : nil) ?? upgraded.flatMap(ArtworkImageCache.cachedImage)

        Color.clear
            .overlay {
                if let displayed {
                    Image(uiImage: displayed)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    Rectangle()
                        .fill(.quaternary)
                        .overlay {
                            Image(systemName: isCircular ? "person.fill" : "music.note")
                                .font(.title3)
                                .foregroundStyle(.tertiary)
                        }
                }
            }
            .clipped()
            .clipShape(isCircular ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
        .task(id: upgraded) {
            guard let rawURL = url, let targetKey = upgraded else {
                loadedImage = nil
                loadedKey = nil
                return
            }
            if let hit = ArtworkImageCache.cachedImage(for: targetKey) {
                loadedImage = hit
                loadedKey = targetKey
                return
            }
            let fetched = await ArtworkImageCache.shared.image(for: rawURL, pixels: pixelSize)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.18)) {
                loadedImage = fetched
                loadedKey = targetKey
            }
        }
    }
}
