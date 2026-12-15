import SwiftUI
import YTMKit

/// What a YouTube or YouTube Music link is, before it plays or opens: its cover, title and kind, and for a
/// link with a time, whether to start there. One that won't play says why.
struct OpenLinkSheet: View {
    @Environment(Player.self) private var player
    @Environment(\.page) private var page
    @Environment(\.showsNowPlaying) private var showsNowPlaying
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var found: Result<LinkTarget, any Error>?
    @State private var startsWhereLinkSays = true

    init(request: OpenLinkRequest) {
        _text = State(initialValue: request.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Open Link").fontWeight(.bold)
                Text("A link to a song, video, album, playlist or artist on YouTube or YouTube Music.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            TextField("Link", text: $text, prompt: Text(verbatim: "https://music.youtube.com/…"))
                .labelsHidden()
            LinkPreview(text: text, found: found, startsWhereLinkSays: $startsWhereLinkSays)
                .frame(minHeight: 54)
            HStack {
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                ForEach(buttons.reversed(), id: \.self) { action in
                    if action == buttons.first {
                        Button(action.title) { perform(action) }.keyboardShortcut(.defaultAction)
                    } else {
                        Button(action.title) { perform(action) }
                    }
                }
                .disabled(target == nil)
            }
        }
        .padding(20)
        .frame(width: 460)
        .task(id: text) { await lookUp() }
    }

    private var target: LinkTarget? { try? found?.get() }

    /// The link's actions as buttons, the first the default: a link's time is the checkbox's.
    private var buttons: [LinkAction] { target?.actions.filter { $0 != .playFromStart } ?? [.play] }

    private func lookUp() async {
        found = nil
        guard let link = YouTubeLink(text) else { return }
        try? await Task.sleep(for: .milliseconds(250))   // a pause in the typing
        guard !Task.isCancelled else { return }
        let result: Result<LinkTarget, any Error>
        do { result = .success(try await ytm.open(link)) } catch { result = .failure(error) }
        if !Task.isCancelled { found = result }
    }

    private func cancel() { dismiss() }

    private func perform(_ action: LinkAction) {
        guard let target else { return }
        let action = action == .play && !startsWhereLinkSays ? .playFromStart : action
        target.perform(action, on: player) { page in
            showsNowPlaying?.wrappedValue = false
            self.page?.wrappedValue = page
        }
        dismiss()
    }
}
