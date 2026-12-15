import SwiftUI

/// The card over the Downloads list: what downloads are for, and Remove All… (asked first).
struct DownloadsBanner: View {
    @Environment(Downloads.self) private var downloads
    @State private var confirmsRemoval = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.to.line")
                .font(.title)   // 22 pt
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Plays without a connection").fontWeight(.semibold)
                Text("Downloads stay on this Mac, in the folder set in Settings › Downloads.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Remove All…", action: confirmRemoval)
                .controlSize(.small)
                .disabled(downloads.index.items.isEmpty)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(.fill.quaternary, in: .rect(cornerRadius: 12))
        .confirmationDialog("Remove all downloads?", isPresented: $confirmsRemoval) {
            Button("Remove All", role: .destructive, action: removeAll)
        } message: {
            Text("Their files go to the Trash. Songs still play when you're online.")
        }
    }

    private func confirmRemoval() { confirmsRemoval = true }
    private func removeAll() { downloads.removeAll() }
}
