import Foundation

/// Per-song lyrics timing offset in seconds (positive advances lyrics earlier, clamped to ±15 s).
@MainActor
final class LyricsOffsetStore {
    static let step: Double = 0.5
    private static let limit: Double = 15.0
    private static let storageKey = "neiro.ios.lyricsOffsets"

    private let defaults: UserDefaults
    private var offsets: [String: Double]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.offsets = defaults.dictionary(forKey: Self.storageKey) as? [String: Double] ?? [:]
    }

    func offset(for videoID: String?) -> Double {
        guard let videoID else { return 0 }
        return offsets[videoID] ?? 0
    }

    @discardableResult
    func setOffset(_ raw: Double, for videoID: String) -> Double {
        let clamped = min(max(raw, -Self.limit), Self.limit)
        let rounded = (clamped * 2).rounded() / 2
        if rounded == 0 {
            offsets.removeValue(forKey: videoID)
        } else {
            offsets[videoID] = rounded
        }
        defaults.set(offsets, forKey: Self.storageKey)
        return rounded
    }

    static func formatted(_ offset: Double) -> String {
        if abs(offset) < 0.05 { return "0.0s" }
        return String(format: "%+.1fs", offset)
    }
}
