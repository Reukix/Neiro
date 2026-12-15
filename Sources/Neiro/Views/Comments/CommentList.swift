import SwiftUI
import YTMKit

/// The comments, lazily: shimmering stand-ins while the first page or another order loads, then the comments, and at
/// the end the next page's stand-ins, whose coming into view loads it.
struct CommentList: View {
    let comments: SongComments
    /// The first page is on its way.
    let isLoading: Bool

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if isLoading || comments.isSorting {
                    CommentSkeleton()
                } else if comments.comments.isEmpty {
                    Text("No comments yet. Be the first.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    ForEach(comments.comments) { CommentRow(comment: $0, comments: comments) }
                    if comments.loadingMoreFailed {
                        Button("Couldn't load more comments. Try Again", action: loadMore)
                            .buttonStyle(.plain)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    } else if let token = comments.continuation {
                        CommentSkeleton(count: 2).task(id: token) { await comments.loadMore() }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
    }

    private func loadMore() {
        Task { await comments.loadMore() }
    }
}
