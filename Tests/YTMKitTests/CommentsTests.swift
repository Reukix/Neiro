import Testing
@testable import YTMKit

/// Now Playing's Comments tab. The fixtures' listeners and words are placeholders, never anyone's real comments.
@Suite struct CommentsParsing {
    @Test func tabToken() throws {
        let tabs = Pages.watchNext(try fixture("watch_next"))
        #expect(tabs.commentsToken == "Eg0SC0JTVHNuV29zbFA0GAYyHCINIgtCU1Rzbldvc2xQNEILQlNUc25Xb3NsUDRqC0JTVHNuV29zbFA0")
        #expect(Pages.watchNext(try fixture("watch_next_comments_off")).commentsToken == nil,
                "turned off, the tab is an unselectable message")
    }

    @Test func firstPage() throws {
        let page = Pages.comments(try fixture("comments"))
        #expect(page.count == "4,401,652 Comments")
        #expect(page.sorts.map(\.title) == ["Top", "Newest"])
        #expect(page.sorts.map(\.isSelected) == [true, false])
        #expect(page.createParams == nil, "signed out, there's nothing to comment with")
        #expect(page.continuation != nil)
        #expect(page.comments.map(\.text) == ["[Comment 1]", "[Comment 2]", "[Comment 3]"])

        let first = try #require(page.comments.first)
        #expect(first.id == "UgwqYNb3KIV4w_sMuSl4AaABAg")
        #expect(first.author == "@listener1")
        #expect(first.published == "6 days ago")
        #expect(first.likes == "2.6K")
        #expect(first.replies == "119 replies")
        #expect(first.repliesToken != nil)
        #expect(!first.isCreator && !first.isHearted && first.vote == nil)
        #expect(!first.canRate && first.replyParams == nil, "signed out, its buttons ask you to sign in")
        #expect(page.comments[1].likesWithYours == "990")
    }

    @Test func gif() throws {
        let page = Pages.comments(try fixture("comments_gif_time"))
        let comment = try #require(page.comments.first { $0.gif != nil })
        #expect(comment.text.isEmpty, "only a GIF: no words")
        let gif = try #require(comment.gif)
        #expect(gif.url.host() == "i.ytimg.com")
        #expect(gif.width == 498 && gif.height == 334)
        #expect(Pages.comments(try fixture("comments")).comments.allSatisfy { $0.gif == nil })
    }

    @Test func times() throws {
        let page = Pages.comments(try fixture("comments_gif_time"))
        let comment = try #require(page.comments.first { !$0.times.isEmpty })
        let time = try #require(comment.times.first)
        #expect(comment.text[time.range] == "2:42:13")
        #expect(time.seconds == 2 * 3600 + 42 * 60 + 13)
        #expect(time.videoID == "bHEWvAk_v2k")
        #expect(page.comments.first { $0.gif != nil }?.times == [])
    }

    @Test func emojis() throws {
        let page = Pages.comments(try fixture("comments_gif_time"))
        let picture = try #require(page.emojis[":elbowcough:"])
        #expect(picture.host() == "yt3.ggpht.com" && picture.absoluteString.hasSuffix("=w48-h48-c-k-nd"))
        #expect(page.emojis.count == 2)
        #expect(Pages.comments(try fixture("comment_replies")).emojis.isEmpty, "a thread's page has no header")
    }

    @Test func replies() throws {
        let page = Pages.comments(try fixture("comment_replies"))
        #expect(page.count == nil && page.sorts.isEmpty, "a thread's page has no header")
        #expect(page.comments.map(\.author) == ["@listener1", "@listener2"])
        #expect(page.comments.allSatisfy { $0.repliesToken == nil && $0.replies == nil })
        #expect(page.continuation != nil, "Show more replies")
    }
}

extension Live {
    /// The song's tabs, then its first page of comments. Asserts shapes only.
    @Test func comments() async throws {
        let token = try #require(try await live.watchNext(videoID: liveSong).commentsToken)
        let page = try await live.comments(token)
        #expect(page.count != nil)
        #expect(!page.comments.isEmpty)
        #expect(page.sorts.count == 2)
    }
}
