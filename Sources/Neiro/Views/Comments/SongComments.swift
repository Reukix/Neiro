import Foundation
import Observation
import YTMKit

/// Now Playing's Comments tab for the song playing. Nothing is asked for until the tab shows; then each list is a
/// page of its own, fetched when it's wanted: the next one as the list reaches its end, a thread's replies when it
/// opens, the other order when it's picked. All of it starts over when another song plays.
@MainActor @Observable
final class SongComments {
    /// A thread opened under its comment.
    struct Thread {
        var replies: [Comment] = []
        var continuation: String?
        var isLoading = true
    }

    /// What the box at the foot answers: the thread a reply goes under, and whose comment it answers.
    struct ReplyTarget: Equatable {
        let thread: String
        let params: String
        let author: String
    }

    /// The song these are for.
    private(set) var videoID: String?
    /// The first page (the count, the orders, what posting needs). Nil while it loads; `.success(nil)` when the
    /// song's comments are turned off.
    private(set) var first: Result<CommentsPage?, any Error>?
    private(set) var comments: [Comment] = []
    private(set) var continuation: String?
    private(set) var loadingMoreFailed = false
    /// Another order on its way: the list shimmers.
    private(set) var isSorting = false
    private(set) var threads: [String: Thread] = [:]
    private(set) var openThreads: Set<String> = []
    /// Likes and dislikes given here, over what YouTube sent (nil: taken back).
    private(set) var votes: [String: Comment.Vote?] = [:]
    var replyTarget: ReplyTarget?
    var draft = ""
    private(set) var isPosting = false
    var postError: String?

    /// The first page for `videoID`: nil while it loads, or while another song's is showing.
    func first(for videoID: String?) -> Result<CommentsPage?, any Error>? {
        videoID == self.videoID ? first : nil
    }

    /// The song's first page, once a song (a failure is tried again the next time the tab shows).
    func load(_ videoID: String?, extras: SongExtras) async {
        guard let videoID else { return }
        if videoID != self.videoID { reset(videoID) }
        if case .success = first { return }
        first = nil
        do {
            var page: CommentsPage?
            if let token = try await extras.tabIDs(videoID).commentsToken { page = try await ytm.comments(token) }
            guard videoID == self.videoID else { return }
            first = .success(page)
            comments = page?.comments ?? []
            continuation = page?.continuation
        } catch where !Task.isCancelled && videoID == self.videoID {
            first = .failure(error)
        } catch {}
    }

    /// The next page, as the list reaches its end.
    func loadMore() async {
        guard let token = continuation, let videoID else { return }
        loadingMoreFailed = false
        do {
            let page = try await ytm.comments(token)
            guard videoID == self.videoID, token == continuation else { return }
            let seen = Set(comments.map(\.id))
            comments += page.comments.filter { !seen.contains($0.id) }
            continuation = page.continuation
        } catch where !Task.isCancelled && videoID == self.videoID {
            loadingMoreFailed = true
        } catch {}
    }

    /// The order showing, by its token, for the sort menu: picking another loads the list in that order.
    var sortToken: String {
        get { sorts.first(where: \.isSelected)?.token ?? sorts.first?.token ?? "" }
        set {
            guard let sort = sorts.first(where: { $0.token == newValue }) else { return }
            Task { await self.sort(by: sort) }
        }
    }

    /// YouTube's own emoji by shortcut (":elbowcough:"), from the first page: a thread's pages don't list them.
    var emojis: [String: URL] {
        if case .success(let page?)? = first { page.emojis } else { [:] }
    }

    /// Top and Newest, once the first page is in.
    var sorts: [CommentSort] {
        if case .success(let page?)? = first { page.sorts } else { [] }
    }

    /// Top or Newest: the list starts over in that order, its threads closed.
    func sort(by sort: CommentSort) async {
        guard case .success(let page?)? = first, !sort.isSelected, !isSorting, let videoID else { return }
        isSorting = true
        defer { isSorting = false }
        do {
            let sorted = try await ytm.comments(sort.token)
            guard videoID == self.videoID else { return }
            // A sort's page has the same header, with this order picked.
            first = .success(sorted.sorts.isEmpty ? page : sorted)
            comments = sorted.comments
            continuation = sorted.continuation
            threads = [:]
            openThreads = []
        } catch {
            postError = String(localized: "Couldn't sort the comments: \(error.localizedDescription)")
        }
    }

    /// Opens a comment's replies (their first page, the first time) or closes them.
    func toggleReplies(_ comment: Comment) async {
        if openThreads.remove(comment.id) != nil { return }
        openThreads.insert(comment.id)
        guard threads[comment.id] == nil, let token = comment.repliesToken else { return }
        threads[comment.id] = Thread()
        await loadReplies(comment.id, token: token)
    }

    /// The thread's next replies ("Show more replies").
    func moreReplies(_ commentID: String) async {
        guard let token = threads[commentID]?.continuation, threads[commentID]?.isLoading == false else { return }
        threads[commentID]?.isLoading = true
        await loadReplies(commentID, token: token)
    }

    private func loadReplies(_ commentID: String, token: String) async {
        let videoID = videoID
        let page = try? await ytm.comments(token)
        guard videoID == self.videoID else { return }
        if let incoming = page?.comments {
            var existingIDs = Set(threads[commentID]?.replies.map(\.id) ?? [])
            let uniqueIncoming = incoming.filter { existingIDs.insert($0.id).inserted }
            threads[commentID]?.replies += uniqueIncoming
        }
        threads[commentID]?.continuation = page?.continuation ?? (page == nil ? token : nil)   // failed: offer it again
        threads[commentID]?.isLoading = false
    }

    /// How the account rates it: as given here, else as YouTube sent it.
    func vote(of comment: Comment) -> Comment.Vote? {
        if let given = votes[comment.id] { given } else { comment.vote }
    }

    /// Likes or dislikes it, or takes that back when it's already so: at once, and back as it was (saying why) if
    /// YouTube refuses.
    func rate(_ comment: Comment, _ vote: Comment.Vote) {
        let current = self.vote(of: comment)
        let new: Comment.Vote? = current == vote ? nil : vote
        votes[comment.id] = .some(new)
        Task {
            do {
                try await ytm.rate(comment, from: current, to: new)
            } catch {
                votes[comment.id] = .some(current)
                postError = String(localized: "YouTube didn't take that: \(error.localizedDescription)")
            }
        }
    }

    /// Reply on a comment or a reply: the box answers it. A reply's author is named first, as YouTube does.
    func reply(to comment: Comment, in thread: String) {
        guard let params = comment.replyParams else { return }
        replyTarget = ReplyTarget(thread: thread, params: params, author: comment.author)
        if thread != comment.id, !draft.hasPrefix(comment.author) { draft = comment.author + " " + draft }
        postError = nil
    }

    /// Posts what's in the box: a comment goes to the top, a reply to the end of its thread, opened.
    func post(as account: AccountInfo?) async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isPosting, case .success(let page?)? = first, let videoID else { return }
        isPosting = true
        postError = nil
        defer { isPosting = false }
        let target = replyTarget
        do {
            let posted: Comment?
            if let target {
                posted = try await ytm.postReply(text, params: target.params)
            } else if let params = page.createParams {
                posted = try await ytm.postComment(text, params: params)
            } else {
                return
            }
            guard videoID == self.videoID else { return }
            let mine = posted
                ?? Comment(posted: text, by: account?.handle ?? account?.name ?? "", avatar: account?.photo)
            if let target {
                if threads[target.thread] == nil {
                    let existingToken = comments.first { $0.id == target.thread }?.repliesToken
                    threads[target.thread] = Thread(replies: [mine], continuation: existingToken, isLoading: false)
                } else {
                    threads[target.thread]?.replies.append(mine)
                }
                openThreads.insert(target.thread)
            } else {
                comments.insert(mine, at: 0)
            }
            draft = ""
            replyTarget = nil
        } catch {
            postError = target == nil
                ? String(localized: "Couldn't post your comment: \(error.localizedDescription)")
                : String(localized: "Couldn't post your reply: \(error.localizedDescription)")
        }
    }

    /// Starts over for another song.
    private func reset(_ videoID: String) {
        self.videoID = videoID
        first = nil
        comments = []
        continuation = nil
        loadingMoreFailed = false
        isSorting = false
        threads = [:]
        openThreads = []
        votes = [:]
        replyTarget = nil
        draft = ""
        postError = nil
    }
}
