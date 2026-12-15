import SwiftUI
import YTMKit

/// Now Playing's Comments tab: the song's YouTube comments, Top or Newest, a page at a time as the list reaches its
/// end, with the box to comment in at its foot. Every wait shows grey comments with a light passing over them.
struct CommentsPanel: View {
    let extras: SongExtras
    let comments: SongComments
    @Environment(Player.self) private var player

    var body: some View {
        let videoID = player.current?.videoID
        let first = comments.first(for: videoID)
        Group {
            switch first {
            case .success(nil)?:
                ContentUnavailableView("Comments are turned off", systemImage: "text.bubble",
                                       description: Text("Whoever uploaded this song turned its comments off."))
            case .failure(let error)?:
                ContentUnavailableView {
                    Label("Couldn't load comments", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error.localizedDescription)
                } actions: {
                    Button("Try Again", action: retry)
                }
            case nil where videoID == nil:
                ContentUnavailableView("No comments", systemImage: "text.bubble",
                                       description: Text("Comments on the song playing show here."))
            default:
                let page = if case .success(let page?)? = first { page } else { CommentsPage?.none }
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        if let count = page?.count {
                            Text(count).fontWeight(.semibold).lineLimit(1)
                        } else if page == nil {
                            Capsule().frame(width: 110, height: 11)
                                .shimmering()
                                .foregroundStyle(.fill.tertiary)
                                .accessibilityHidden(true)
                        }
                        Spacer(minLength: 8)
                        CommentSortMenu(comments: comments)
                    }
                    .padding(.leading, 20)
                    .padding(.trailing, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 4)
                    CommentList(comments: comments, isLoading: page == nil)
                    CommentComposer(comments: comments, page: page)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: videoID) { await comments.load(videoID, extras: extras) }   // only once the tab shows
    }

    private func retry() {
        Task { await comments.load(player.current?.videoID, extras: extras) }
    }
}
