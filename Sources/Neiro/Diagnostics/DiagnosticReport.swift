import AppKit
import SwiftUI

/// Settings › Advanced's report: the versions, the settings, the system's look settings, the window, the account as
/// counts, the player, then the log. Nothing in it says who you are: the log is redacted as it's written, and the
/// rest is read from a list of what it may say.
enum DiagnosticReport {
    static let titlesKey = "diagnosticsSongTitles"
    /// The log lines Copy takes: enough to see what led up to a problem, small enough for a GitHub issue.
    static let tail = 200

    /// Neiro's own settings the report shows: none holds a path, an ID or a name.
    @MainActor private static let settingKeys = [
        "liquidGlass", "livingArtwork", "playerStyle", "appearance", "accent", LaunchPage.key, "menuBarExtra",
        MenuBarDisplayMode.key, MenuBarDisplayMode.prefersTranslationKey, "menuBarTab", SongNotifications.key, UpdateFrequency.key, "discordPresence", "reportHistory",
        "restrictedMode", "autoplay", "lyricsSource", "lyricsTextSize", "showLyricsTranslation", "downloadLyrics", "keepPlaylistsDownloaded",
        "miniPlayerForm", "miniPlayerKeepsOnTop", "miniPlayerOnAllSpaces", "miniPlayerPanel", "nowPlayingShowsPanel",
        "nowPlayingTab", "nowPlayingPanelWidth", titlesKey
    ]

    /// Everything but the log, read where it lives: the player, the account, AppKit.
    @MainActor static func facts(player: Player, account: Account) -> [(String, JSONValue)] {
        let defaults = UserDefaults.standard
        let info = Bundle.main.infoDictionary ?? [:]
        let window = NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }
        let workspace = NSWorkspace.shared
        #if DEBUG
        let configuration = "debug"
        #else
        let configuration = "release"
        #endif
        return [
            ("report", "Neiro diagnostics"),
            ("created", .string(Date.now.formatted(.iso8601))),
            ("app", [
                "version": .string(info["CFBundleShortVersionString"] as? String ?? "unbundled"),
                "build": .string(info["CFBundleVersion"] as? String ?? "none"),
                "configuration": .string(configuration),
                "location": .string((Bundle.main.bundlePath as NSString).abbreviatingWithTildeInPath)
            ]),
            ("mac", [
                "macOS": .string(ProcessInfo.processInfo.operatingSystemVersionString
                    .replacing("Version ", with: "").replacing("Build ", with: "")),
                "model": .string(model),
                "memory": .string("\(ProcessInfo.processInfo.physicalMemory >> 30) GB"),
                "locale": .string(Locale.current.identifier),
                "language": .string(Locale.preferredLanguages.first ?? "none"),
                "displays": .array(NSScreen.screens.map {
                    .string("\(Int($0.frame.width))×\(Int($0.frame.height)) @\(Int($0.backingScaleFactor))x")
                })
            ]),
            ("system", [
                "appearance": .string(defaults.bool(forKey: "AppleInterfaceStyleSwitchesAutomatically") ? "automatic"
                    : defaults.string(forKey: "AppleInterfaceStyle") == "Dark" ? "dark" : "light"),
                "accent": .string(accentName(defaults.object(forKey: "AppleAccentColor") as? Int)),
                // Liquid Glass's Clear or Tinted as macOS 26.1 stores it, raw: what each value means isn't documented.
                "glassTintAmount": defaults.object(forKey: "NSGlassTintAmount").map(JSONValue.init) ?? "not set",
                "wallpaperTinting": .bool(!defaults.bool(forKey: "AppleReduceDesktopTinting")),
                "reduceTransparency": .bool(workspace.accessibilityDisplayShouldReduceTransparency),
                "increaseContrast": .bool(workspace.accessibilityDisplayShouldIncreaseContrast),
                "reduceMotion": .bool(workspace.accessibilityDisplayShouldReduceMotion)
            ]),
            ("settings", .object(settingKeys.map { ($0, defaults.object(forKey: $0).map(JSONValue.init) ?? "default") }
                + [("crossfade", encoded(player.settings)), ("sound", encoded(player.sound))])),
            ("window", window.map {
                ["size": .string("\(Int($0.frame.width))×\(Int($0.frame.height))"),
                 "fullScreen": .bool($0.styleMask.contains(.fullScreen))]
            } ?? .null),
            ("account", [
                "signedIn": .bool(account.isSignedIn),
                "premium": account.current?.isPremium.map(JSONValue.bool) ?? .null,
                "accounts": .int(account.accounts.count),
                "brandChannels": .int(account.current?.channels.count ?? 0),
                "asBrandChannel": .bool(account.identity?.pageID != nil)
            ]),
            ("player", [
                "state": .string(player.isPlaying ? "playing" : player.current == nil ? "stopped" : "paused"),
                "song": player.current.map { .string($0.logged) } ?? .null,
                "position": .string("\(Int(player.position)) s of \(Int(player.duration)) s"),
                "live": .bool(player.isLive),
                "queue": .int(player.queue.count),
                "shuffle": .bool(player.isShuffled),
                "repeat": .string(player.repeatMode.rawValue),
                "lastError": player.lastError.map { .string(DiagnosticLog.redact($0, secrets: [])) } ?? .null
            ])
        ]
    }

    /// The report, as Copy puts it on the clipboard: `facts`, then the log's last lines (all of them with
    /// `wholeLog`), songs shown or numbered. Off the main actor: the log can be 5 MB.
    @concurrent static func make(_ facts: [(String, JSONValue)], titles: Bool, wholeLog: Bool) async -> String {
        let lines = await DiagnosticLog.shared.lines(last: wholeLog ? nil : tail)
        let json = JSONValue.object(facts + [("log", .array(lines.map(JSONValue.string)))]).rendered()
        return DiagnosticLog.songs(in: json, titles: titles)
    }

    /// The report with what was left out of it ([account], [song 1]…) in `tint`.
    @concurrent static func styled(_ report: String, tint: Color) async -> AttributedString {
        var styled = AttributedString(report)
        for match in report.matches(of: /\[(?:account|email|playlist|song \d+)\]/) {
            if let range = Range(match.range, in: styled) { styled[range].foregroundColor = tint }
        }
        return styled
    }

    /// Save…'s file, written off the main actor: with the whole log, it can be 5 MB.
    @concurrent static func write(_ report: String, to url: URL) async throws {
        try report.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func encoded(_ value: some Encodable) -> JSONValue {
        guard let data = try? JSONEncoder().encode(value),
              let object = try? JSONSerialization.jsonObject(with: data) else { return .null }
        return JSONValue(object)
    }

    /// The Mac's model identifier ("Mac16,10").
    private static var model: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var bytes = [UInt8](repeating: 0, count: size)
        sysctlbyname("hw.model", &bytes, &size, nil, 0)
        return String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8) ?? "unknown"
    }

    /// `AppleAccentColor`: none is Multicolor, -1 Graphite to 6 Pink.
    private static func accentName(_ number: Int?) -> String {
        guard let number else { return "multicolor" }
        let names = [-1: "graphite", 0: "red", 1: "orange", 2: "yellow", 3: "green", 4: "blue", 5: "purple", 6: "pink"]
        return names[number] ?? "\(number)"
    }
}
