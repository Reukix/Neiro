import SwiftUI
import YTMKit

/// A top-level comment's replies: "119 replies" opens them in place (shimmering while they come), Show More Replies
/// adds the next ones.
struct CommentThread: View {
    let comment: Comment
    let comments: SongComments

    var body: some View {
        let thread = comments.threads[comment.id]
        let isOpen = comments.openThreads.contains(comment.id)
        if comment.replies != nil || thread?.replies.isEmpty == false {
            Button(action: toggle) {
                HStack(spacing: 5) {
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .bold))
                    Text(isOpen ? String(localized: "Hide replies") : comment.replies ?? String(localized: "Replies"))
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 8)
            }
            .buttonStyle(GlyphButtonStyle(size: 26))
            .padding(.leading, -8)
        }
        if isOpen, let thread {
            ForEach(thread.replies) { CommentRow(comment: $0, comments: comments, thread: comment.id) }
            if thread.isLoading {
                CommentSkeleton(count: 2, isReply: true)
            } else if thread.continuation != nil {
                Button(action: showMore) {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        Text("Show More Replies")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 8)
                }
                .buttonStyle(GlyphButtonStyle(size: 26))
                .padding(.leading, 24)
            }
        }
    }

    private func toggle() { Task { await comments.toggleReplies(comment) } }
    private func showMore() { Task { await comments.moreReplies(comment.id) } }
}
