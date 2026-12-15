import SwiftUI

/// The update window's buttons, following Update Now: offered, installing (Neiro restarts when it's
/// done), or failed with the reason and the release page as the way out.
struct UpdateFooter: View {
    let release: AppRelease
    @Environment(UpdateChecker.self) private var updates
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: 10) {
            switch updates.installState {
            case .idle:
                Text("Neiro restarts to finish, so the music stops for a moment.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Update Later", action: close).keyboardShortcut(.cancelAction)
                Button("Update Now", action: updates.install).keyboardShortcut(.defaultAction)
            case .installing:
                ProgressView().controlSize(.small)
                Text("Installing v\(release.version)…").font(.callout).foregroundStyle(.secondary)
                Spacer()
            case .failed(let reason):
                Text("Couldn't update. \(reason)").font(.callout).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button("Open Release Page", action: updates.openReleasePage)
                Button("Close", action: close).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func close() { dismiss() }
}
