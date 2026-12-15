import SwiftUI

/// The update window: the notes for every version since this one, newest first, then Update Later /
/// Update Now. Without an update to offer (Check for Updates… found none, or is still looking), it
/// says so instead. Opening it counts as having seen the update.
struct UpdateView: View {
    @Environment(UpdateChecker.self) private var updates

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let release = updates.available, let current = updates.currentVersion {
                UpdateHeader(title: String(localized: "Neiro v\(release.version) is available"),
                             detail: String(localized: "You have v\(current)."))
                ReleaseNotesList(notes: release.notes(since: current))
                UpdateFooter(release: release)
            } else {
                UpdateStatus()
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear(perform: updates.markSeen)
        .onDisappear(perform: updates.clearFailure)
    }
}
