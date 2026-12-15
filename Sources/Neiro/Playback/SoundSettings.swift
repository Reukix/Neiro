import Foundation

/// Settings › Sound: what's done to the music on its way out.
struct SoundSettings: Codable, Sendable, Equatable {
    var matchesLoudness = true
    /// The playback rate; the pitch holds (see `Player.load`).
    var speed: Float = 1

    /// A deck's volume for a song `loudnessDb` above YouTube's −14 LUFS target: turned down by that much,
    /// so every song sounds as loud and a fade between two has no jump.
    func level(loudnessDb: Double?) -> Float {
        // ponytail: only ever down, as AVPlayer's volume stops at 1 and the HLS we play takes no audio
        // tap; quieter songs stay as they are. Boosting them needs our own decoding into AVAudioEngine.
        guard matchesLoudness, let db = loudnessDb, db > 0 else { return 1 }
        return Float(pow(10, -db / 20))
    }
}

extension SoundSettings {
    private static let key = "sound"

    static var saved: SoundSettings {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? .init()
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}
