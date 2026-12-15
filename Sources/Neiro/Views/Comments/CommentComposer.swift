import SwiftUI
import YTMKit

/// The foot of Now Playing's Comments, always in reach: the box to comment in, or, signed out, Sign In….
struct CommentComposer: View {
    let comments: SongComments
    /// The first page; nil while it loads (the box is there, not yet usable).
    let page: CommentsPage?
    @Environment(Account.self) private var account
    @State private var signingIn = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !account.isSignedIn {
                HStack(spacing: 10) {
                    Text("Sign in to comment, reply, and like or dislike comments.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Sign In…") { signingIn = true }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
            } else if page == nil || page?.createParams != nil || comments.replyTarget != nil {
                CommentBox(comments: comments, isReady: page != nil)
            } else {
                Text("You can't comment on this song.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            if let error = comments.postError {
                Text(error)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, account.isSignedIn ? 38 : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .overlay(alignment: .top) {
            Rectangle().fill(.white.opacity(0.14)).frame(height: 1).padding(.horizontal, 14)
        }
        .sheet(isPresented: $signingIn) {
            SignInView(onSignedIn: signIn)
        }
    }

    private func signIn(cookies: String) {
        Task { await account.signIn(cookies: cookies) }
    }
}
