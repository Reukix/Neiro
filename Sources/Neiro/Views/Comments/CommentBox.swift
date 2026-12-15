import SwiftUI
import YTMKit

/// The box to comment in. Reply on a comment makes it a reply to that one ("Replying to @…", ✕ to stop); Cancel and
/// Comment show once you're in it, and ⌘↩ posts.
struct CommentBox: View {
    let comments: SongComments
    /// The first page is in, so there's something to post to.
    let isReady: Bool
    @Environment(Account.self) private var account
    @FocusState private var isFocused: Bool

    var body: some View {
        @Bindable var comments = comments
        let isEmpty = comments.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isReply = comments.replyTarget != nil
        VStack(alignment: .leading, spacing: 8) {
            if let target = comments.replyTarget {
                HStack(spacing: 4) {
                    Text("Replying to").foregroundStyle(.secondary)
                    Text(target.author).fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength: 4)
                    Button("Don't Reply", systemImage: "xmark", action: stopReplying)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 9, weight: .bold))
                        .buttonStyle(GlyphButtonStyle(size: 20))
                        .background(.white.opacity(0.12), in: .circle)
                        .help("Don't reply")
                }
                .font(.system(size: 12))
                .padding(.leading, 38)
            }
            HStack(alignment: .bottom, spacing: 10) {
                ArtworkView(url: account.info?.photo)
                    .frame(width: 28, height: 28)
                    .clipShape(.circle)
                    .padding(.bottom, 3)
                    .accessibilityHidden(true)
                TextField(isReply ? "Add a reply…" : "Add a comment…", text: $comments.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...5)
                    .focused($isFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.white.opacity(0.1), in: .rect(cornerRadius: 17))
                    .overlay {
                        RoundedRectangle(cornerRadius: 17)
                            .strokeBorder(.tint, lineWidth: 2)
                            .opacity(isFocused ? 0.7 : 0)
                    }
                    .disabled(!isReady || comments.isPosting)
            }
            if isFocused || !comments.draft.isEmpty || isReply {
                HStack(spacing: 8) {
                    Text("⌘↩ to post").font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Button("Cancel", action: cancel)
                        .buttonStyle(.bordered)
                    Button(comments.isPosting ? "Posting…" : isReply ? "Reply" : "Comment", action: post)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(isEmpty || comments.isPosting)
                }
                .controlSize(.small)
                .buttonBorderShape(.capsule)
                .padding(.leading, 38)
            }
        }
        .onChange(of: comments.replyTarget) { _, target in
            if target != nil { isFocused = true }
        }
    }

    private func stopReplying() { comments.replyTarget = nil }

    private func cancel() {
        comments.draft = ""
        comments.replyTarget = nil
        isFocused = false
    }

    private func post() {
        Task {
            await comments.post(as: account.info)
            if comments.draft.isEmpty { isFocused = false }
        }
    }
}
