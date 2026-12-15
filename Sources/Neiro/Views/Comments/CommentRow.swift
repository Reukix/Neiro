import SwiftUI
import YTMKit

/// A comment, or a reply under one: picture, @handle (the uploader's on a pill, as YouTube marks it) and when, the
/// words, then Like, Dislike and Reply. A top-level comment has its thread under it.
struct CommentRow: View {
    let comment: Comment
    let comments: SongComments
    /// A reply's thread: its top-level comment's id. Nil for a top-level comment.
    var thread: String?

    var body: some View {
        let isReply = thread != nil
        HStack(alignment: .top, spacing: isReply ? 8 : 10) {
            ArtworkView(url: comment.avatar)
                .frame(width: isReply ? 24 : 32, height: isReply ? 24 : 32)
                .clipShape(.circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(comment.author)
                        .font(.system(size: isReply ? 12 : 12.5, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, comment.isCreator ? 6 : 0)
                        .padding(.vertical, comment.isCreator ? 1 : 0)
                        .background(.white.opacity(comment.isCreator ? 0.22 : 0), in: .capsule)
                    Text(comment.published)
                        .font(.system(size: isReply ? 11.5 : 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                if !comment.text.isEmpty {   // some are only a GIF
                    CommentText(text: comment.text, times: comment.times, emojis: comments.emojis)
                }
                if let gif = comment.gif { CommentGIF(gif: gif) }
                CommentButtons(comment: comment, comments: comments, thread: thread ?? comment.id)
                if !isReply { CommentThread(comment: comment, comments: comments) }
            }
        }
        .padding(.vertical, isReply ? 6 : 10)
        .padding(.horizontal, isReply ? 0 : 6)
        .accessibilityElement(children: .contain)
    }
}
