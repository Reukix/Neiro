import SwiftUI

/// Settings › General › Updates: how often Neiro looks for a new version, and a look right now.
/// `UpdateChecker` reads the same default.
struct UpdatesSettingsSection: View {
    @Environment(UpdateChecker.self) private var updates
    @Environment(\.openWindow) private var openWindow
    @AppStorage(UpdateFrequency.key) private var frequency = UpdateFrequency.standard

    var body: some View {
        Section("Updates") {
            Picker(selection: $frequency) {
                ForEach(UpdateFrequency.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Check for updates")
                Text("New versions come from Neiro's releases on GitHub.")
            }
            .disabled(updates.currentVersion == nil)
            LabeledContent {
                if updates.available != nil {
                    Button("View Update…", action: viewUpdate)
                } else {
                    Button("Check Now", action: checkNow)
                        .disabled(updates.currentVersion == nil || updates.isChecking)
                }
            } label: {
                Text(updates.currentVersion.map { String(localized: "Version \($0)") }
                     ?? String(localized: "Development build"))
                Text(status)
            }
        }
    }

    private var status: String {
        guard updates.currentVersion != nil else { return String(localized: "Update checks need the packaged app.") }
        if updates.isChecking { return String(localized: "Checking…") }
        if let available = updates.available { return String(localized: "Version \(available.version) is available.") }
        if updates.checkError != nil { return String(localized: "Couldn't check for updates.") }
        guard let last = updates.lastChecked else { return String(localized: "Not checked yet.") }
        let formatted = last.formatted(date: .abbreviated, time: .shortened)
        return String(localized: "Up to date. Last checked \(formatted).")
    }

    private func checkNow() {
        Task { await updates.check(userAsked: true) }
    }

    private func viewUpdate() { UpdateWindow.show(openWindow) }
}
