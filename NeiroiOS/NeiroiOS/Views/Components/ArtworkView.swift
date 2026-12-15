import CryptoKit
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

/// Thread-safe decoded `UIImage` memory + disk cache with off-main-thread downsampling,
/// GPU bitmap pre-decoding, and in-flight deduplication for zero-hitch cold starts and 120 Hz scrolling.
actor ArtworkImageCache {
    static let shared = ArtworkImageCache()

    nonisolated(unsafe) private static let memoryCache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 240
        cache.totalCostLimit = 80 << 20
        return cache
    }()

    private static let diskDirectory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = caches.appendingPathComponent("NeiroArtwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private var inFlight: [URL: Task<UIImage?, Never>] = [:]
    private var writesSincePrune = 0

    nonisolated static func cachedImage(for url: URL) -> UIImage? {
        memoryCache.object(forKey: url as NSURL)
    }

    func preload(url: URL?, pixels: Int) async {
        guard let url else { return }
        _ = await image(for: url, pixels: pixels)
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
            // 1. Check lightweight persistent disk cache for instant cold-start covers.
            if let diskImage = await Self.loadFromDisk(key: upgraded, maxPixels: pixels) {
                Self.storeInMemory(diskImage, for: upgraded)
                return diskImage
            }

            // 2. Fetch over network, decode off-thread, and persist raw bytes to disk.
            var fetched = await Self.fetchAndDecode(upgraded, maxPixels: pixels, cacheKey: upgraded)
            if fetched == nil && upgraded != rawURL {
                fetched = await Self.fetchAndDecode(rawURL, maxPixels: pixels, cacheKey: upgraded)
            }
            if let fetched {
                Self.storeInMemory(fetched, for: upgraded)
            }
            return fetched
        }
        inFlight[upgraded] = task
        let result = await task.value
        inFlight[upgraded] = nil
        if result != nil {
            writesSincePrune += 1
            if writesSincePrune >= 40 {
                writesSincePrune = 0
                Self.pruneDiskCacheIfNeeded()
            }
        }
        return result
    }

    func clearDiskCache() {
        Self.memoryCache.removeAllObjects()
        guard let dir = Self.diskDirectory else { return }
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private static func storeInMemory(_ image: UIImage, for key: URL) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        memoryCache.setObject(image, forKey: key as NSURL, cost: cost)
    }

    private static func diskFileURL(for key: URL) -> URL? {
        guard let dir = diskDirectory else { return nil }
        let digest = SHA256.hash(data: Data(key.absoluteString.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(hex).appendingPathExtension("img")
    }

    private static func loadFromDisk(key: URL, maxPixels: Int) async -> UIImage? {
        guard let fileURL = diskFileURL(for: key),
              let data = try? Data(contentsOf: fileURL),
              !data.isEmpty else { return nil }
        return await decode(data: data, maxPixels: maxPixels)
    }

    private static func fetchAndDecode(_ url: URL, maxPixels: Int, cacheKey: URL) async -> UIImage? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.cachePolicy = .returnCacheDataElseLoad
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              !data.isEmpty else {
            return nil
        }
        if let fileURL = diskFileURL(for: cacheKey) {
            try? data.write(to: fileURL, options: .atomic)
        }
        return await decode(data: data, maxPixels: maxPixels)
    }

    private static func decode(data: Data, maxPixels: Int) async -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return UIImage(data: data)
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

    private static func pruneDiskCacheIfNeeded() {
        guard let dir = diskDirectory,
              let files = try? FileManager.default.contentsOfDirectory(
                  at: dir,
                  includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                  options: .skipsHiddenFiles
              ),
              files.count > 420 else { return }
        let sorted = files.sorted { lhs, rhs in
            let d1 = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let d2 = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return d1 < d2
        }
        for stale in sorted.prefix(files.count - 320) {
            try? FileManager.default.removeItem(at: stale)
        }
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
