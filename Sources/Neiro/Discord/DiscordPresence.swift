import Foundation
import Observation

/// "Listening to Neiro" on the user's Discord profile while Settings › Discord says so. Discord may
/// not be running, or may quit and come back: Neiro keeps trying, quietly.
@MainActor
final class DiscordPresence {
    /// The "Neiro" application's ID, from the Discord Developer Portal (discord.com/developers/applications).
    /// Discord shows the activity under that app's name.
    // TODO: Replace with your own Discord application ID for Neiro.
    static let applicationID = "1579255514687348858"
    /// Discord takes 5 activity updates per 20 s.
    nonisolated static let rateLimit = (updates: 5, seconds: 20.0)

    private let player: Player
    private var setting: NSKeyValueObservation?
    private var session: Task<Void, Never>?
    private var watching: Task<Void, Never>?
    private var flushing: Task<Void, Never>?
    private var connection: DiscordIPC?
    /// The player's song as Discord should show it, and what Discord was last sent.
    private var wanted: DiscordActivity?
    private var shown: DiscordActivity?
    private var sends: [Date] = []

    init(player: Player) { self.player = player }

    /// Follows the setting from now on.
    func start() {
        setting = UserDefaults.standard.observe(\.discordPresence, options: .initial) { [weak self] defaults, _ in
            let isOn = defaults.discordPresence
            Task { @MainActor in self?.setEnabled(isOn) }
        }
    }

    /// Seconds until another update fits Discord's rate limit, given when the latest ones went out.
    nonisolated static func delay(after sends: [Date], now: Date) -> TimeInterval {
        guard sends.count >= rateLimit.updates else { return 0 }
        return max(0, rateLimit.seconds - now.timeIntervalSince(sends[sends.count - rateLimit.updates]))
    }

    private func setEnabled(_ isOn: Bool) {
        guard isOn != (session != nil) else { return }
        guard isOn else {
            // Ending the session clears the activity and closes the socket.
            for task in [session, watching, flushing] { task?.cancel() }
            (session, watching, flushing, connection, wanted) = (nil, nil, nil, nil, nil)
            return
        }
        session = Task { await run() }
        // This fires on each of the player's 0.1 s ticks; `flush` lets only real changes through.
        watching = Task { [player] in
            await observeChanges {
                DiscordActivity(song: player.current, isPlaying: player.isPlaying,
                                position: player.position, duration: player.duration)
            } _: { activity in
                wanted = activity
                flush()
            }
        }
    }

    /// Connects whenever Discord is there, trying again every 20 s while it isn't.
    private func run() async {
        while !Task.isCancelled {
            if let ipc = try? await DiscordIPC.connect(clientID: Self.applicationID) {
                await withTaskCancellationHandler {
                    await serve(ipc)
                } onCancel: {
                    ipc.send(.frame, DiscordActivity.command(nil))
                    ipc.close()
                }
            }
            try? await Task.sleep(for: .seconds(20))
        }
    }

    /// Shows the song, then reads Discord's replies (and pings) until it goes away.
    private func serve(_ ipc: DiscordIPC) async {
        guard !Task.isCancelled else { return }   // turned off while connecting
        (connection, shown) = (ipc, nil)
        devLog("discord: connected")
        flush()
        do {
            while true {
                let reply = try await ipc.receive()
                if reply["evt"] as? String == "ERROR" {
                    devLog("discord: \((reply["data"] as? [String: Any])?["message"] as? String ?? "error")")
                }
            }
        } catch {
            devLog("discord: \(error.localizedDescription)")
        }
        if connection === ipc { connection = nil }
    }

    /// Sends the newest activity if Discord's is out of date, as soon as the rate limit allows;
    /// changes made while it waits fold into the one that goes out.
    private func flush() {
        guard let connection, flushing == nil, DiscordActivity.needsUpdate(from: shown, to: wanted) else { return }
        let wait = Self.delay(after: sends, now: .now)
        guard wait <= 0 else {
            flushing = Task {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                flushing = nil
                flush()
            }
            return
        }
        connection.send(.frame, DiscordActivity.command(wanted))
        shown = wanted
        sends = Array((sends + [.now]).suffix(Self.rateLimit.updates))
    }
}

private extension UserDefaults {
    /// Settings › Discord's toggle (`@AppStorage("discordPresence")`), for KVO: the name is the key.
    @objc dynamic var discordPresence: Bool { bool(forKey: "discordPresence") }
}
