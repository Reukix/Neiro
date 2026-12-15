import SwiftUI

/// Settings › General › Check for updates. Every 5 minutes unless changed, so a fix reaches people
/// soon after it's out; Never turns the checker off.
enum UpdateFrequency: String, CaseIterable, Identifiable {
    case everyFiveMinutes, hourly, daily, weekly, never

    static let key = "updateCheckFrequency"
    static let standard = everyFiveMinutes

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .everyFiveMinutes: "Every 5 Minutes"
        case .hourly: "Hourly"
        case .daily: "Daily"
        case .weekly: "Weekly"
        case .never: "Never"
        }
    }

    /// Whether a check is owed, given the last one that reached GitHub.
    func isDue(lastChecked: Date?, now: Date = .now) -> Bool {
        let interval: TimeInterval = switch self {
        case .everyFiveMinutes: 5 * 60
        case .hourly: 60 * 60
        case .daily: 24 * 60 * 60
        case .weekly: 7 * 24 * 60 * 60
        case .never: .infinity
        }
        guard let lastChecked else { return self != .never }
        return now.timeIntervalSince(lastChecked) >= interval
    }
}
