import SwiftUI
import YTMKit

/// Save to Playlist's last row, New Playlist…, which opens in place: a name, who can see it, Cancel and
/// Create. Create makes the playlist with the song (songs) in it and closes the popover.
struct NewPlaylistFooter: View {
    let songs: [QueueItem]
    let done: () -> Void
    @Environment(Account.self) private var account
    @State private var isOpen = false
    @State private var title = ""
    @State private var privacy = PlaylistPrivacy.private
    @FocusState private var naming: Bool

    var body: some View {
        if isOpen {
            form
        } else {
            Button(action: open) {
                HStack(spacing: 9) {
                    plus
                    Text("New Playlist…")
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(RowButtonStyle())
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                plus
                Text("New Playlist").fontWeight(.semibold)
            }
            .frame(height: 30)
            .accessibilityAddTraits(.isHeader)
            TextField("Name", text: $title, prompt: Text("Playlist Name"))
                .textFieldStyle(.roundedBorder)
                .focused($naming)
            HStack(spacing: 8) {
                Text("Privacy").foregroundStyle(.secondary).accessibilityHidden(true)
                Picker("Privacy", selection: $privacy) {
                    Label("Private", systemImage: "lock").tag(PlaylistPrivacy.private)
                    Label("Unlisted", systemImage: "link").tag(PlaylistPrivacy.unlisted)
                    Label("Public", systemImage: "globe").tag(PlaylistPrivacy.public)
                }
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 0)
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Create", action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedTitle.isEmpty)
            }
        }
        .padding(EdgeInsets(top: 0, leading: 8, bottom: 4, trailing: 8))
        .onAppear { naming = true }
    }

    /// A plus on a soft tile, where a playlist's cover would be.
    private var plus: some View {
        Image(systemName: "plus")
            .font(.system(size: 13, weight: .semibold))
            .frame(width: 28, height: 28)
            .background(.fill.tertiary, in: .rect(cornerRadius: 5))
            .accessibilityHidden(true)
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func open() { isOpen = true }

    private func cancel() { isOpen = false }

    /// Closes at once; YouTube's answer comes as the banner, or a failure as the account's alert.
    private func create() {
        let saver = account.saver, title = trimmedTitle, privacy = self.privacy, songs = self.songs
        guard !title.isEmpty else { return }
        Task { await saver.create(title: title, privacy: privacy, with: songs) }
        done()
    }
}
