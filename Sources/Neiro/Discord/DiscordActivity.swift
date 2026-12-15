import Foundation

/// What Discord shows for the playing song: the RPC activity object, as JSON (snake_case keys).
struct DiscordActivity: Encodable, Equatable, Sendable {
    /// Milliseconds since 1970; with both, Discord draws the song's progress bar.
    struct Timestamps: Encodable, Equatable, Sendable {
        var start: Int64
        var end: Int64?
    }

    /// Images by https URL, which Discord fetches through its media proxy.
    struct Assets: Encodable, Equatable, Sendable {
        var largeImage: String
        var largeText: String?
        var smallImage: String?
        var smallText: String?
    }

    struct Button: Encodable, Equatable, Sendable {
        var label: String
        var url: String
    }

    /// The app icon, the copy on the site (512 px).
    // TODO: Update to your hosted Neiro app icon URL.
    static let icon = "https://neiro.dev/icon.png"

    /// Listening: "Listening to Neiro".
    var type = 2
    /// Details: the member list reads "Listening to <song>" rather than "Listening to Neiro".
    var statusDisplayType = 2
    var details: String
    var state: String
    var timestamps: Timestamps
    var assets: Assets
    var buttons: [Button]

    /// The song while it plays; nil (no activity) while paused or with nothing playing.
    init?(song: QueueItem?, isPlaying: Bool, position: Double, duration: Double, now: Date = .now) {
        guard let song, isPlaying else { return nil }
        details = Self.fit(song.title)
        state = Self.fit(song.artist)
        let length = duration > 0 ? duration : song.duration ?? 0
        let start = Int64((now.timeIntervalSince1970 - position) * 1000)
        timestamps = Timestamps(start: start, end: length > 0 ? start + Int64(length * 1000) : nil)
        let album = song.album.flatMap { $0.isEmpty ? nil : Self.fit($0) }
        // 512 px: sharp wherever Discord draws it. Only https: a local file's path would say whose Mac it is.
        if let cover = song.artworkURL?.artwork(size: 512), cover.scheme == "https" {
            assets = Assets(largeImage: cover.absoluteString, largeText: album,
                            smallImage: Self.icon, smallText: "Neiro")
        } else {
            assets = Assets(largeImage: Self.icon, largeText: album)
        }
        buttons = [Button(label: "Listen on YouTube Music", url: "https://music.youtube.com/watch?v=\(song.videoID)")]
    }

    /// Whether Discord should hear about `new` while it shows `old`: something besides the clock
    /// changed, or the clock moved by more than 2 s (a seek). Playback's own ticks don't count.
    static func needsUpdate(from old: DiscordActivity?, to new: DiscordActivity?) -> Bool {
        guard let old, var new else { return (old == nil) != (new == nil) }
        let moved = max(abs(new.timestamps.start - old.timestamps.start),
                        abs((new.timestamps.end ?? 0) - (old.timestamps.end ?? 0)))
        new.timestamps = old.timestamps
        return new != old || moved > 2000
    }

    /// The SET_ACTIVITY request for `activity`; nil clears it. Discord ties it to the pid.
    static func command(_ activity: DiscordActivity?, pid: Int32 = ProcessInfo.processInfo.processIdentifier,
                        nonce: UUID = UUID()) -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        // `"activity": null` rather than leaving it out: that's what clears it.
        let json = activity.flatMap { try? JSONSerialization.jsonObject(with: encoder.encode($0)) } ?? NSNull()
        let command: [String: Any] = ["cmd": "SET_ACTIVITY", "args": ["pid": pid, "activity": json],
                                      "nonce": nonce.uuidString]
        return (try? JSONSerialization.data(withJSONObject: command)) ?? Data()
    }

    /// Discord turns down text shorter than 2 or longer than 128 (UTF-16) characters.
    private static func fit(_ text: String) -> String {
        var text = text
        while text.utf16.count > 128 { text.removeLast() }
        while text.utf16.count < 2 { text += "\u{2800}" }   // a blank Braille cell: not whitespace, so not trimmed
        return text
    }
}
