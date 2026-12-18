import Foundation

/// A song's YouTube comments, from its watch-next Comments tab (`WatchNext.commentsToken`). Each list is a page
/// of its own: the first, the next ones, a thread's replies and the other order are all `comments(_:)` with
/// that list's token.
public struct CommentsPage: Sendable, Hashable {
    /// "4,401,652 Comments", as YouTube writes it; on a first page only.
    public let count: String?
    /// The orders it can be read in (Top, Newest), each with its first page's token; on a first page only.
    public let sorts: [CommentSort]
    /// Signed in, on a first page: what `postComment` needs. Nil signed out.
    public let createParams: String?
    /// YouTube's own emoji, which comments write as text (":elbowcough:"): their pictures (48 px) by shortcut; on a
    /// first page only.
    public let emojis: [String: URL]
    public let comments: [Comment]
    /// The next page's token: as the list reaches its end, or a thread's "Show more replies".
    public let continuation: String?
}

public struct CommentSort: Sendable, Hashable, Identifiable {
    /// "Top", "Newest", in the account's language.
    public let title: String
    public let token: String
    public let isSelected: Bool

    public var id: String { token }
}

public struct Comment: Sendable, Hashable, Identifiable {
    public enum Vote: Sendable, Hashable { case like, dislike }

    /// A GIF posted with a comment (some comments are only one): an animated WebP, and its size in pixels.
    public struct GIF: Sendable, Hashable {
        public let url: URL
        public let width: Int
        public let height: Int
    }

    public let id: String
    /// The author's @handle.
    public let author: String
    public let avatar: URL?
    /// "6 days ago".
    public let published: String
    /// A time in its words that YouTube links ("2:42:13"): where it is, and the second of the video it's for.
    public struct Time: Sendable, Hashable {
        public let range: Range<String.Index>
        public let seconds: Int
        public let videoID: String
    }

    /// Its words; empty when it's only a GIF.
    public let text: String
    /// The times in `text` that seek.
    public let times: [Time]
    public let gif: GIF?
    /// Its likes as YouTube writes them ("2.6K"), nil for none; `likesWithYours` counts your like too.
    public let likes: String?
    public let likesWithYours: String?
    /// The uploader's own comment, which YouTube marks.
    public let isCreator: Bool
    /// The uploader's heart.
    public let isHearted: Bool
    /// Signed in: how you rated it.
    public let vote: Vote?
    /// A top-level comment's replies ("119 replies"), and the token for their first page; nil without any.
    public let replies: String?
    public let repliesToken: String?
    /// Signed in: what `postReply` needs.
    public let replyParams: String?
    /// Signed in: the `perform_comment_action` actions, by `like`, `unlike`, `dislike`, `undislike`.
    let actions: [String: String]

    /// Signed in, so it can be liked, disliked and answered.
    public var canRate: Bool { !actions.isEmpty }

    /// The account's own comment, just posted, when YouTube's answer didn't show it: it can't be rated or
    /// answered until the list is loaded again.
    public init(posted text: String, by author: String, avatar: URL?) {
        self.init(id: UUID().uuidString, author: author, avatar: avatar, published: String(localized: "Just now"),
                  text: text, times: [], gif: nil, likes: nil, likesWithYours: nil, isCreator: false,
                  isHearted: false, vote: nil, replies: nil, repliesToken: nil, replyParams: nil, actions: [:])
    }

    init(id: String, author: String, avatar: URL?, published: String, text: String, times: [Time], gif: GIF?,
         likes: String?,
         likesWithYours: String?, isCreator: Bool, isHearted: Bool, vote: Vote?, replies: String?,
         repliesToken: String?, replyParams: String?, actions: [String: String]) {
        self.id = id
        self.author = author
        self.avatar = avatar
        self.published = published
        self.text = text
        self.times = times
        self.gif = gif
        self.likes = likes
        self.likesWithYours = likesWithYours
        self.isCreator = isCreator
        self.isHearted = isHearted
        self.vote = vote
        self.replies = replies
        self.repliesToken = repliesToken
        self.replyParams = replyParams
        self.actions = actions
    }
}

extension YTMClient {
    /// A list of comments, from `WatchNext.commentsToken`, a `CommentSort`, `CommentsPage.continuation` or
    /// `Comment.repliesToken`.
    public func comments(_ token: String) async throws -> CommentsPage {
        Pages.comments(try await call("next", ["continuation": .string(token)]))
    }

    /// Rates a comment as the account, from the vote it shows (`current`) to `vote`; nil takes it back.
    public func rate(_ comment: Comment, from current: Comment.Vote?, to vote: Comment.Vote?) async throws {
        guard auth != nil else { throw YTMError.signedOut }
        let key = switch vote {
        case .like: "like"
        case .dislike: "dislike"
        case nil: current == .dislike ? "undislike" : "unlike"
        }
        guard let action = comment.actions[key] else { throw YTMError.badResponse("no \(key) action") }
        _ = try await call("comment/perform_comment_action", ["actions": [.string(action)]])
    }

    /// Posts a comment (`CommentsPage.createParams`); the comment as YouTube shows it, nil when its answer
    /// doesn't say.
    public func postComment(_ text: String, params: String) async throws -> Comment? {
        guard auth != nil else { throw YTMError.signedOut }
        let answer = try await call("comment/create_comment",
                                    ["createCommentParams": .string(params), "commentText": .string(text)])
        return Pages.postedComment(answer)
    }

    /// Answers a comment or a reply (`Comment.replyParams`); the reply, nil when the answer doesn't say.
    public func postReply(_ text: String, params: String) async throws -> Comment? {
        guard auth != nil else { throw YTMError.signedOut }
        let answer = try await call("comment/create_comment_reply",
                                    ["createReplyParams": .string(params), "commentText": .string(text)])
        return Pages.postedComment(answer)
    }
}

extension Pages {
    /// A comments page: its items are in `onResponseReceivedEndpoints` (a reload for a first page, an append
    /// for the rest), each comment's words, author and buttons in `frameworkUpdates` entities that its view
    /// model names by key.
    static func comments(_ v: JSON) -> CommentsPage {
        let items = v["onResponseReceivedEndpoints"].array.flatMap { endpoint in
            endpoint["reloadContinuationItemsCommand"]["continuationItems"].array
                + endpoint["appendContinuationItemsAction"]["continuationItems"].array
        }
        let entities = Self.entities(v)
        let header = items.lazy.map { $0["commentsHeaderRenderer"] }.first { !$0.isNull } ?? .null
        let sorts = header["sortMenu"]["sortFilterSubMenuRenderer"]["subMenuItems"].array.compactMap { item in
            item["continuation"]["reloadContinuationData"]["continuation"].string.map {
                CommentSort(title: item["title"].string ?? "", token: $0, isSelected: item["selected"].bool ?? false)
            }
        }
        var emojis: [String: URL] = [:]
        for emoji in header["customEmojis"].array {
            guard let picture = emoji["image"]["thumbnails"].array.last?["url"].string.flatMap(URL.init(string:))
            else { continue }
            for shortcut in emoji["shortcuts"].array.compactMap(\.string) { emojis[shortcut] = picture }
        }
        return CommentsPage(
            count: text(header["countText"]),
            sorts: sorts,
            createParams: header["createRenderer"].first("createCommentParams")?.string,
            emojis: emojis,
            comments: items.compactMap { comment($0["commentThreadRenderer"], entities) },
            continuation: items.lazy.compactMap { continuationToken($0["continuationItemRenderer"]) }.first)
    }

    /// The comment `create_comment` or `create_comment_reply` made: under one of its `actions`' `contents`.
    static func postedComment(_ v: JSON) -> Comment? {
        let entities = Self.entities(v)
        return v["actions"].array.lazy.compactMap { action in
            action.object?.values.lazy.compactMap { act -> Comment? in
                let contents = act["contents"]
                return comment(contents["commentThreadRenderer"], entities)
                    ?? comment(["commentViewModel": contents], entities)
            }.first
        }.first
    }

    /// A thread (top level or a reply): its view model's entities, and its replies' first page.
    private static func comment(_ thread: JSON, _ entities: [String: JSON]) -> Comment? {
        let model = thread["commentViewModel"]["commentViewModel"].isNull
            ? thread["commentViewModel"] : thread["commentViewModel"]["commentViewModel"]
        func entity(_ key: String) -> JSON { model[key].string.flatMap { entities[$0] } ?? .null }
        let payload = entity("commentKey")["commentEntityPayload"]
        guard let id = payload["properties"]["commentId"].string ?? model["commentId"].string,
              let words = payload["properties"]["content"]["content"].string else { return nil }
        let state = entity("toolbarStateKey")["engagementToolbarStateEntityPayload"]
        let surface = entity("toolbarSurfaceKey")["engagementToolbarSurfaceEntityPayload"]
        var actions: [String: String] = [:]
        for key in ["like", "unlike", "dislike", "undislike"] {
            actions[key] = surface["\(key)Command"]["innertubeCommand"]["performCommentActionEndpoint"]["action"].string
        }
        let surfaceEntity = entity("commentSurfaceKey")["commentSurfaceEntityPayload"]
        let attachment = surfaceEntity["imageAttachmentViewModel"]["commentImageAttachmentViewModel"]
        let gif = attachment["image"]["sources"][0]["url"].string.flatMap(URL.init(string:)).map {
            Comment.GIF(url: $0, width: attachment["width"].int ?? 0, height: attachment["height"].int ?? 0)
        }
        let replies = thread["replies"]["commentRepliesRenderer"]
        let toolbar = payload["toolbar"], author = payload["author"]
        let vote: Comment.Vote? = switch state["likeState"].string {
        case "TOOLBAR_LIKE_STATE_LIKED": .like
        case "TOOLBAR_LIKE_STATE_DISLIKED": .dislike
        default: nil
        }
        return Comment(
            id: id,
            author: author["displayName"].string ?? "",
            avatar: author["avatarThumbnailUrl"].string.flatMap(URL.init(string:)),
            published: payload["properties"]["publishedTime"].string ?? "",
            text: words,
            times: times(payload["properties"]["content"]["commandRuns"], in: words),
            gif: gif,
            likes: toolbar["likeCountNotliked"].string.flatMap { $0.isEmpty ? nil : $0 },
            likesWithYours: toolbar["likeCountLiked"].string.flatMap { $0.isEmpty ? nil : $0 },
            isCreator: author["isCreator"].bool ?? false,
            isHearted: state["heartState"].string == "TOOLBAR_HEART_STATE_HEARTED",
            vote: vote,
            replies: text(replies["viewReplies"]["buttonRenderer"]["text"]),
            repliesToken: replies["subThreads"].array.lazy
                .compactMap { continuationToken($0["continuationItemRenderer"]) }.first,
            replyParams: surface["replyCommand"].first("createReplyParams")?.string,
            actions: actions)
    }

    /// The runs of a comment's words that seek its video, found by their UTF-16 offsets (as JavaScript counts).
    private static func times(_ runs: JSON, in words: String) -> [Comment.Time] {
        runs.array.compactMap { run in
            let watch = run["onTap"]["innertubeCommand"]["watchEndpoint"]
            let utf16 = words.utf16
            guard let seconds = watch["startTimeSeconds"].int, let videoID = watch["videoId"].string,
                  let start = run["startIndex"].int, let length = run["length"].int,
                  start >= 0, length > 0,
                  let low = utf16.index(utf16.startIndex, offsetBy: start, limitedBy: utf16.endIndex),
                  let high = utf16.index(low, offsetBy: length, limitedBy: utf16.endIndex),
                  let lower = String.Index(low, within: words), let upper = String.Index(high, within: words)
            else { return nil }
            return Comment.Time(range: lower..<upper, seconds: seconds, videoID: videoID)
        }
    }

    /// The token of a list's next page: shown at its end, or behind a "Show more replies" button.
    private static func continuationToken(_ item: JSON) -> String? {
        item["continuationEndpoint"]["continuationCommand"]["token"].string
            ?? item["button"]["buttonRenderer"]["command"]["continuationCommand"]["token"].string
    }

    /// `frameworkUpdates`' entities by key.
    private static func entities(_ v: JSON) -> [String: JSON] {
        var byKey: [String: JSON] = [:]
        for mutation in v["frameworkUpdates"]["entityBatchUpdate"]["mutations"].array {
            if let key = mutation["entityKey"].string { byKey[key] = mutation["payload"] }
        }
        return byKey
    }
}
