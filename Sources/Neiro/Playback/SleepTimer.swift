import Foundation
import Observation

/// Pauses the music after a while (the menu bar panel's Sleep timer). Not kept across launches.
@MainActor @Observable
final class SleepTimer {
    static let choices = [15, 30, 45, 60, 90, 120]

    /// The length chosen, 0 for off. Setting it starts the countdown again.
    var minutes = 0 { didSet { schedule() } }
    /// When it pauses; nil while off.
    private(set) var ends: Date?
    @ObservationIgnored private let player: Player
    @ObservationIgnored private var countdown: Task<Void, Never>?

    init(player: Player) { self.player = player }

    private func schedule() {
        countdown?.cancel()
        guard minutes > 0 else { return ends = nil }
        let length = Duration.seconds(minutes * 60)
        ends = .now.addingTimeInterval(TimeInterval(minutes * 60))
        countdown = Task { [weak self] in
            try? await Task.sleep(for: length)
            guard !Task.isCancelled else { return }
            self?.fire()
        }
    }

    private func fire() {
        if player.isPlaying { player.togglePlay() }
        countdown = nil
        minutes = 0
    }
}
