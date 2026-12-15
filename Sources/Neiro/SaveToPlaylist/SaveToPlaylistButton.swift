import SwiftUI

extension EnvironmentValues {
    /// Set by ⇧⌘S (Save to Playlist…): the + of the player on screen opens, and sets it back.
    @Entry var saveToPlaylistRequest: Binding<Bool>?
}

/// The + beside Like: Save to Playlist for the song, in a popover. Only while signed in.
struct SaveToPlaylistButton: View {
    let song: QueueItem?
    /// The edge the popover's arrow points from; it flips where there's no room.
    var arrowEdge: Edge = .bottom
    /// Opens on ⇧⌘S: the + of the player on screen.
    var answersShortcut = false
    /// Kept in step with the popover, for a place that would otherwise hide the button under it.
    var isOpen: Binding<Bool>?
    @Environment(Account.self) private var account
    @Environment(\.saveToPlaylistRequest) private var request
    /// The song the popover is open for: it stays that song when the next one starts.
    @State private var saving: QueueItem?

    var body: some View {
        if account.isSignedIn {
            Button("Save to Playlist", systemImage: "text.badge.plus", action: toggle)
                .labelStyle(.iconOnly)
                .foregroundStyle(saving == nil ? .secondary : .primary)
                .help("Save to Playlist… ⇧⌘S")
                .disabled(song == nil)
                .popover(item: $saving, arrowEdge: arrowEdge) { SaveToPlaylistPopover(songs: [$0]) }
                .onChange(of: request?.wrappedValue == true, initial: true) { _, asked in
                    guard asked, answersShortcut, let song else { return }
                    request?.wrappedValue = false
                    saving = song
                }
                .onChange(of: saving == nil) { _, closed in isOpen?.wrappedValue = !closed }
        }
    }

    private func toggle() { saving = saving == nil ? song : nil }
}
