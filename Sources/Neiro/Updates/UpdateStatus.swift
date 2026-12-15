import SwiftUI

/// The update window with no update to offer: Check for Updates… is still looking, found Neiro up to
/// date, or couldn't reach GitHub.
struct UpdateStatus: View {
    @Environment(UpdateChecker.self) private var updates
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            UpdateHeader(title: title, detail: detail)
            HStack {
                Spacer()
                if updates.isChecking {
                    ProgressView().controlSize(.small)
                } else {
                    Button("OK", action: close).keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    private var title: String {
        if updates.isChecking {
            String(localized: "Checking for updates…")
        } else if updates.checkError == nil {
            String(localized: "Neiro is up to date")
        } else {
            String(localized: "Couldn't check for updates")
        }
    }

    private var detail: String {
        guard let current = updates.currentVersion else {
            return String(localized: "Update checks need the packaged app.")
        }
        if !updates.isChecking, let error = updates.checkError { return error }
        return String(localized: "You have v\(current).")
    }

    private func close() { dismiss() }
}
