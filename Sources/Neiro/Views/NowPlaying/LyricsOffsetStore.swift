import Foundation

/// Remembers per-song lyric timing offsets (in seconds) so MV/live tracks stay aligned with studio
/// LRC files from NetEase or QQ Music. Positive offsets advance lyrics earlier; negative offsets delay them.
@MainActor
final class LyricsOffsetStore {
    static let step: Double = 0.5
    static let range: ClosedRange<Double> = -15.0...15.0
    static let maxEntries = 200

    private static let offsetsKey = "lyricsTimeOffsets"
    private static let orderKey = "lyricsTimeOffsetOrder"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func offset(for videoID: String?) -> Double {
        guard let videoID,
              let stored = defaults.dictionary(forKey: Self.offsetsKey) as? [String: Double],
              let value = stored[videoID] else { return 0 }
        return Self.normalize(value)
    }

    @discardableResult
    func setOffset(_ rawValue: Double, for videoID: String) -> Double {
        let value = Self.normalize(rawValue)
        var stored = (defaults.dictionary(forKey: Self.offsetsKey) as? [String: Double]) ?? [:]
        var order = defaults.stringArray(forKey: Self.orderKey) ?? Array(stored.keys)
        order.removeAll { $0 == videoID }

        if value == 0 {
            stored.removeValue(forKey: videoID)
        } else {
            stored[videoID] = value
            order.append(videoID)
            while order.count > Self.maxEntries {
                let oldest = order.removeFirst()
                stored.removeValue(forKey: oldest)
            }
        }

        defaults.set(stored, forKey: Self.offsetsKey)
        defaults.set(order, forKey: Self.orderKey)
        return value
    }

    static func normalize(_ raw: Double) -> Double {
        let clamped = min(max(raw, range.lowerBound), range.upperBound)
        let rounded = (clamped * 10).rounded() / 10
        return abs(rounded) < 0.05 ? 0 : rounded
    }

    static func formatted(_ offset: Double) -> String {
        let clean = normalize(offset)
        if clean == 0 { return "0.0s" }
        return String(format: "%+.1fs", clean)
    }
}
