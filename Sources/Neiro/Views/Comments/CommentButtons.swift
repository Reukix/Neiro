import SwiftUI
import YTMKit

/// Under a comment: Like with its count, Dislike (YouTube shows no count), Reply, and the uploader's heart. Signed
/// out, Like and Dislike are dimmed and there's no Reply.
struct CommentButtons: View {
    let comment: Comment
    let comments: SongComments
    /// The thread a reply to it goes under.
    let thread: String
    @Environment(Account.self) private var account
    @Environment(Player.self) private var player

    var body: some View {
        let vote = comments.vote(of: comment)
        let likes = vote == .like ? comment.likesWithYours : comment.likes
        HStack(spacing: 0) {
            Button(action: like) {
                HStack(spacing: 5) {
                    Image(systemName: vote == .like ? "hand.thumbsup.fill" : "hand.thumbsup")
                    if let likes { Text(likes).monospacedDigit() }
                }
                .padding(.horizontal, 8)
            }
            .disabled(!comment.canRate)
            .help(account.isSignedIn ? "" : String(localized: "Sign in to like comments"))
            .accessibilityLabel(vote == .like ? "Unlike" : "Like")
            .accessibilityValue(likes ?? "")
            Button(vote == .dislike ? "Remove Dislike" : "Dislike",
                   systemImage: vote == .dislike ? "hand.thumbsdown.fill" : "hand.thumbsdown", action: dislike)
                .labelStyle(.iconOnly)
                .disabled(!comment.canRate)
                .help(account.isSignedIn ? "" : String(localized: "Sign in to dislike comments"))
            if account.isSignedIn, comment.replyParams != nil {
                Button("Reply", action: reply)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 8)
            }
            if comment.isHearted {
                ArtworkView(url: player.current?.artworkURL)   // the song's cover stands for its uploader
                    .frame(width: 20, height: 20)
                    .clipShape(.circle)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.red)
                            .offset(x: 3, y: 3)
                    }
                    .padding(.leading, 6)
                    .help("Hearted by the uploader")
                    .accessibilityElement()
                    .accessibilityLabel("Hearted by the uploader")
            }
        }
        .font(.system(size: 12))
        .buttonStyle(GlyphButtonStyle(size: 26))
        .padding(.leading, -8)
        .padding(.top, 2)
    }

    private func like() { comments.rate(comment, .like) }
    private func dislike() { comments.rate(comment, .dislike) }
    private func reply() { comments.reply(to: comment, in: thread) }
}
