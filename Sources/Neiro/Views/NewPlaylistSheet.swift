import SwiftUI
import YTMKit

/// New Playlist: its title, description and who can see it. From a song menu the songs go in it; from ⌘N or the
/// sidebar's + it's made empty and opens; from Save Queue as Playlist… it's made with the queue's songs and opens.
struct NewPlaylistSheet: View {
    let request: NewPlaylistRequest
    @Environment(Account.self) private var account
    @Environment(\.page) private var page
    @Environment(\.showsNowPlaying) private var showsNowPlaying
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var details = ""
    @State private var privacy = PlaylistPrivacy.private

    init(request: NewPlaylistRequest) {
        self.request = request
        _title = State(initialValue: request.title)
    }

    var body: some View {
        Form {
            Section(request.isQueue ? "Save Queue as Playlist" : "New Playlist") {
                TextField("Title", text: $title, prompt: Text("Required"))
                TextField("Description", text: $details, axis: .vertical)
                    .lineLimit(2...5)
                Picker("Privacy", selection: $privacy) {
                    Text("Private").tag(PlaylistPrivacy.private)
                    Text("Unlisted").tag(PlaylistPrivacy.unlisted)
                    Text("Public").tag(PlaylistPrivacy.public)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel, action: cancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create", action: create)
                    .disabled(trimmedTitle.isEmpty)
            }
        }
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func cancel() { dismiss() }

    /// Closes at once; YouTube's answer comes later (the banner, or the new playlist's page), a failure as
    /// the account's alert.
    private func create() {
        let account = self.account, title = trimmedTitle, details = self.details, privacy = self.privacy
        let request = self.request, page = self.page, showsNowPlaying = self.showsNowPlaying
        Task {
            let made = if request.songs.isEmpty {
                await account.createPlaylist(title: title, description: details, privacy: privacy)
            } else {
                await account.saver.create(title: title, description: details, privacy: privacy,
                                           with: request.songs, as: request.isQueue ? .saved : .added)
            }
            // A song menu's stays where it was; the others open, with Now Playing stepping aside.
            guard let made, request.songs.isEmpty || request.isQueue else { return }
            showsNowPlaying?.wrappedValue = false
            page?.wrappedValue = .collection(made.browseID)
        }
        dismiss()
    }
}
