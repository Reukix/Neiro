import SwiftUI
import YTMKit

/// Delete Playlist…'s question, from the playlist's "…" menu or its sidebar row. Delete takes it off YouTube Music
/// for good; `deleted` then runs, to leave its page if that's open.
struct PlaylistDeletion: ViewModifier {
    let playlist: PlaylistCard?
    @Binding var isPresented: Bool
    let deleted: (PlaylistCard) -> Void
    @Environment(Account.self) private var account

    func body(content: Content) -> some View {
        content.confirmationDialog("Delete “\(playlist?.title ?? "")”?", isPresented: $isPresented,
                                  presenting: playlist) { doomed in
            Button("Delete Playlist", role: .destructive) { delete(doomed) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It goes from YouTube Music too, and can’t be brought back.")
        }
    }

    private func delete(_ doomed: PlaylistCard) {
        let account = self.account, deleted = self.deleted
        Task { if await account.deletePlaylist(doomed.browseID) { deleted(doomed) } }
    }
}

extension View {
    func confirmsDeletion(of playlist: PlaylistCard?, isPresented: Binding<Bool>,
                          deleted: @escaping (PlaylistCard) -> Void) -> some View {
        modifier(PlaylistDeletion(playlist: playlist, isPresented: isPresented, deleted: deleted))
    }
}
