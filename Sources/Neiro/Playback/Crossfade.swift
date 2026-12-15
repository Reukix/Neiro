import Foundation

/// How the outgoing song's volume hands over to the incoming one.
enum FadeCurve: String, CaseIterable, Codable, Sendable {
    case equalPower, linear, sCurve
}

/// When the fade starts: `length` before the end of the file, or (Smart) before the end of the music,
/// so a silent outro never leaves dead air.
enum FadeStart: String, CaseIterable, Codable, Sendable {
    case smart, fixed
}

/// Settings › Playback › Crossfade.
struct CrossfadeSettings: Codable, Sendable, Equatable {
    var enabled = true
    var length: Double = 6
    var start: FadeStart = .smart
    var curve: FadeCurve = .equalPower
    var gaplessAlbums = true
    var quickFadeOnSkip = true
}

extension CrossfadeSettings {
    /// Settings saved before a setting existed keep the rest, and get its default.
    init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        let standard = CrossfadeSettings()
        enabled = try saved.decodeIfPresent(Bool.self, forKey: .enabled) ?? standard.enabled
        length = try saved.decodeIfPresent(Double.self, forKey: .length) ?? standard.length
        start = try saved.decodeIfPresent(FadeStart.self, forKey: .start) ?? standard.start
        curve = try saved.decodeIfPresent(FadeCurve.self, forKey: .curve) ?? standard.curve
        gaplessAlbums = try saved.decodeIfPresent(Bool.self, forKey: .gaplessAlbums) ?? standard.gaplessAlbums
        quickFadeOnSkip = try saved.decodeIfPresent(Bool.self, forKey: .quickFadeOnSkip) ?? standard.quickFadeOnSkip
    }
}

/// The crossfade rules, kept pure so they're testable without AVFoundation.
enum Crossfade {
    enum Reason { case natural, skip }

    static let quickFade: Double = 0.8

    /// Gains (0…1) for the outgoing and incoming song at fade progress `t` (0…1).
    /// Equal power keeps the summed loudness steady; linear dips in the middle; S-curve holds each
    /// song longer and swaps quickly in the middle.
    static func gains(at t: Double, curve: FadeCurve) -> (out: Float, in: Float) {
        let t = min(max(t, 0), 1)
        switch curve {
        case .linear:
            return (Float(1 - t), Float(t))
        case .equalPower:
            return (Float(cos(t * .pi / 2)), Float(sin(t * .pi / 2)))
        case .sCurve:
            let s = t * t * (3 - 2 * t)
            return (Float(1 - s), Float(s))
        }
    }

    /// Seconds to fade into the next song, or nil for a straight cut (gapless when natural).
    static func length(reason: Reason, settings: CrossfadeSettings, sameAlbum: Bool) -> Double? {
        guard settings.enabled else { return nil }
        switch reason {
        case .skip:
            return settings.quickFadeOnSkip ? quickFade : nil
        case .natural:
            return sameAlbum && settings.gaplessAlbums ? nil : settings.length
        }
    }
}
