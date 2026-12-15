import SwiftUI

/// One of Settings › Accounts' rows: a Google account on this Mac, its channels, whether it's Premium or in use, and
/// Sign Out, which asks first.
struct AccountRow: View {
    let saved: SavedAccount
    @Environment(Account.self) private var account
    @State private var confirmingSignOut = false

    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: saved.name, photo: saved.photo)
                .accessibilityHidden(true)   // the name beside it says who
            VStack(alignment: .leading, spacing: 2) {
                Text(saved.displayName)
                Text(details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if saved.isPremium == true {
                Text("Premium")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.tint, in: .capsule)
            }
            Button("Sign Out…", action: confirmSignOut)
                .accessibilityLabel("Sign Out of \(saved.displayName)…")
                .confirmationDialog("Sign out of \(saved.displayName)?", isPresented: $confirmingSignOut) {
                    Button("Sign Out", role: .destructive, action: signOut)
                } message: {
                    Text("Neiro forgets this account’s session on this Mac. Your downloads stay.")
                }
        }
    }

    /// "@handle · and its channel Rivera Sound · in use"
    private var details: String {
        var text = saved.handle ?? String(localized: "Signed in with Google")
        let channels = saved.channels.map(\.name)
        if !channels.isEmpty {
            let list = channels.formatted(.list(type: .and))
            text += channels.count > 1
                ? String(localized: " · and its channels \(list)")
                : String(localized: " · and its channel \(list)")
        }
        if account.identity?.account == saved.id {
            text += account.identity?.pageID == nil
                ? String(localized: " · in use")
                : String(localized: ", in use")
        }
        return text
    }

    private func confirmSignOut() {
        confirmingSignOut = true
    }

    private func signOut() {
        Task { await account.signOut(saved.id) }
    }
}
