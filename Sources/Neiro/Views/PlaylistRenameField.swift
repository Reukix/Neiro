import SwiftUI
import YTMKit

/// A sidebar playlist's name being changed in place, as in Finder: Return or a click elsewhere keeps it, Esc
/// doesn't, a blank name never goes.
struct PlaylistRenameField: View {
    let playlist: PlaylistCard
    let done: () -> Void
    @Environment(Account.self) private var account
    @State private var name = ""
    @FocusState private var focused: Bool
    /// Kept or let go: losing the keyboard as the field goes mustn't do it again.
    @State private var closed = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "music.note.list").foregroundStyle(.tint).frame(width: 18).accessibilityHidden(true)
            TextField("Playlist Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(keep)
                .onExitCommand {
                    closed = true
                    done()
                }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .onAppear {
            name = playlist.title
            focused = true
        }
        .onChange(of: focused) { if !focused { keep() } }
    }

    private func keep() {
        guard !closed else { return }
        closed = true
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !new.isEmpty, new != playlist.title {
            let account = self.account, id = playlist.browseID
            Task { await account.renamePlaylist(id, to: new) }
        }
        done()
    }
}
