import Foundation
import Testing
@testable import YTMKit

/// Sign-in pieces that need no account: made-up cookies, inline answers in the shapes ytm-rs
/// and yt-dlp document, and the Liked Music layout from a public playlist.
@Suite struct Session {
    static let cookies = "SOCS=CAISAiAD; SID=sid; SAPISID=abcDEF123/ghiJKL-456; "
        + "__Secure-1PAPISID=onePAPISID_value; __Secure-3PAPISID=threePAPISID_value; SIDCC=old"

    @Test func sapisidHash() throws {
        let jar = YouTubeSession.parse(Self.cookies)
        let header = try YouTubeSession.authorization(cookies: jar, origin: "https://music.youtube.com",
                                                      at: Date(timeIntervalSince1970: 1_700_000_000))
        // sha1("1700000000 <cookie> https://music.youtube.com"), per scheme.
        #expect(header == "SAPISIDHASH 1700000000_920661c8c7a1c70b758683d77e1eb63c39cbaa9d "
            + "SAPISID1PHASH 1700000000_ca63c3830d38401a95371d73a69868c8852abe52 "
            + "SAPISID3PHASH 1700000000_99b967d232ea8c95c276cf84d6d2bd71caa98e62")
        #expect(throws: YTMError.signedOut) {
            try YouTubeSession.authorization(cookies: YouTubeSession.parse("SOCS=x"), origin: "o", at: .now)
        }
    }

    @Test func headers() async throws {
        let session = YouTubeSession(cookies: Self.cookies, authUser: 1, pageID: "123") { _ in }
        let headers = try await session.headers(origin: "https://music.youtube.com")
        #expect(headers["Cookie"] == Self.cookies)
        #expect(headers["Authorization"]?.hasPrefix("SAPISIDHASH ") == true)
        #expect(headers["X-Goog-AuthUser"] == "1")
        #expect(headers["X-Goog-PageId"] == "123")
    }

    @Test func setCookieMerging() async throws {
        let changes = Changes()
        let session = YouTubeSession(cookies: Self.cookies) { changes.append($0) }
        let later = "Wed, 09 Jun 2100 10:18:14 GMT"
        let response = try #require(HTTPURLResponse(
            url: URL(string: "https://music.youtube.com/youtubei/v1/browse")!, statusCode: 200, httpVersion: nil,
            headerFields: ["Set-Cookie": [
                "SIDCC=new; expires=\(later); path=/; domain=.youtube.com; priority=high",  // replaced
                "__Secure-1PSIDTS=ts1; expires=\(later); path=/; domain=.youtube.com; Secure; HttpOnly",  // added
                "SID=; expires=\(later); path=/; domain=.youtube.com",  // empty: a deletion, ignored
                "SAPISID=gone; Max-Age=0; path=/; domain=.youtube.com",  // expired: ignored
                "NID=other; expires=\(later); path=/; domain=.google.com",  // not youtube.com-wide
                "YSC=hostonly; path=/",  // music.youtube.com only
            ].joined(separator: ", ")]
        ))
        await session.received(response)
        let expected = "SOCS=CAISAiAD; SID=sid; SAPISID=abcDEF123/ghiJKL-456; "
            + "__Secure-1PAPISID=onePAPISID_value; __Secure-3PAPISID=threePAPISID_value; SIDCC=new; "
            + "__Secure-1PSIDTS=ts1"
        #expect(await session.cookieHeader == expected)
        #expect(changes.all == [expected])

        // The same cookies again change nothing, and nobody is told.
        await session.received(response)
        #expect(changes.all.count == 1)
    }

    @Test func loggedOutAnswer() {
        let params: JSON = ["params": [["key": "logged_in", "value": "0"]]]
        #expect(YTMClient.isLoggedOut(["responseContext": ["serviceTrackingParams": [params]]]))
        let signedIn: JSON = ["params": [["key": "logged_in", "value": "1"]]]
        #expect(!YTMClient.isLoggedOut(["responseContext": ["serviceTrackingParams": [signedIn]]]))
        #expect(!YTMClient.isLoggedOut(["contents": [:]]))
    }

    @Test func signedOutWithoutSession() async {
        let client = YTMClient()
        await #expect(throws: YTMError.signedOut) { try await client.account() }
        await #expect(throws: YTMError.signedOut) { try await client.likedSongs() }
    }
}

/// Collects `onCookiesChanged` calls.
final class Changes: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []
    func append(_ value: String) { lock.withLock { values.append(value) } }
    var all: [String] { lock.withLock { values } }
}

@Suite struct AccountParsing {
    @Test func accountMenu() {
        // The shape of `account/account_menu` (unverified until a signed-in run; see LiveAuth).
        let header: JSON = [
            "accountName": ["runs": [["text": "Ada Example"]]],
            "channelHandle": ["runs": [["text": "@ada"]]],
            "accountPhoto": ["thumbnails": [["url": "https://yt3.example/s48", "width": 48],
                                            ["url": "https://yt3.example/s88", "width": 88]]],
        ]
        let menu: JSON = ["actions": [["openPopupAction": ["popup": ["multiPageMenuRenderer": [
            "header": ["activeAccountHeaderRenderer": header],
        ]]]]]]
        let info = YTMClient.accountInfo(menu, isPremium: true)
        #expect(info == AccountInfo(name: "Ada Example", handle: "@ada", photo: URL(string: "https://yt3.example/s88"),
                                    isPremium: true))
        #expect(YTMClient.accountInfo(["actions": []], isPremium: nil) == nil)
    }

    @Test func accountList() throws {
        // `account/accounts_list` as YouTube Music sent it (names, ids and pictures replaced): the account's own
        // channel, with its Google ID, then two brand channels it manages, each with the page to act as.
        let list = YTMClient.accountList(try fixture("accounts_list"))
        #expect(list.accountID == "100000000000000000000")
        #expect(list.channels == [
            BrandChannel(pageID: "100000000000000000001", name: "Ada Records", handle: "@adarecords",
                         photo: URL(string: "https://yt3.ggpht.com/example-1=s108-c-k-c0x00ffffff-no-rj")),
            BrandChannel(pageID: "100000000000000000002", name: "Ada Live", handle: "@adalive",
                         photo: URL(string: "https://yt3.ggpht.com/example-2=s108-c-k-c0x00ffffff-no-rj")),
        ])
        #expect(YTMClient.accountList(["actions": []]) == AccountList(accountID: nil, channels: []))
    }

    @Test func premiumLogo() {
        func browse(_ icon: String, _ tooltip: String) -> JSON {
            ["topbar": ["desktopTopbarRenderer": ["logo": ["topbarLogoRenderer": [
                "iconImage": ["iconType": .string(icon)], "tooltipText": ["runs": [["text": .string(tooltip)]]],
            ]]]]]
        }
        // An anonymous answer, as recorded.
        #expect(YTMClient.hasPremiumLogo(browse("YOUTUBE_LOGO", "YouTube Home")) == false)
        #expect(YTMClient.hasPremiumLogo(browse("YOUTUBE_PREMIUM_LOGO", "YouTube Premium Home")) == true)
        #expect(YTMClient.hasPremiumLogo(["contents": [:]]) == nil)
    }

    /// Liked Music (`VLLM`) is laid out as any playlist page; this one is a public playlist.
    @Test func playlistPages() throws {
        let first = Pages.playlist(try fixture("playlist"))
        #expect(first.tracks.map(\.title) == ["Every Breath You Take Video", "Dream On", "Thunderstruck",
                                              "Fortunate Son"])
        #expect(first.tracks[0].videoID == "OMOGaugKpzs")
        #expect(first.tracks[0].artists.map(\.name) == ["The Police"])
        #expect(first.tracks[0].duration == 229)
        #expect(first.continuation == "SCRUBBED_CONTINUATION_TOKEN")

        let more = Pages.playlist(try fixture("playlist_continuation"))
        #expect(more.tracks.count == 2)
        #expect(more.tracks.allSatisfy { !$0.videoID.isEmpty && $0.duration != nil })
        #expect(more.continuation == "SCRUBBED_CONTINUATION_TOKEN")
    }
}

@Suite struct CollectionParsing {
    @Test func album() throws {
        let page = try #require(Pages.collection(try fixture("album"), browseID: "MPREb_m2xZZHGzRl1"))
        #expect(page.title == "Bohemian Rhapsody (The Original Soundtrack)")
        #expect(page.subtitle == "Album • 2018")
        #expect(page.artists.map(\.name) == ["Queen"])
        #expect(page.summary == "22 songs • 1 hour, 20 minutes")
        #expect(page.isAlbum)
        #expect(page.tracks.count == 4)
        #expect(page.tracks[0].title == "20th Century Fox Fanfare")
        #expect(page.tracks[0].duration == 26)
        #expect(page.tracks.allSatisfy { $0.album?.browseID == "MPREb_m2xZZHGzRl1" && !$0.thumbnails.isEmpty },
                "an album's rows take its cover and its link")
        #expect(page.tracks.map { $0.artists.map(\.name) } == [["Queen"], ["Queen"], ["Smile"], ["Queen"]],
                "a row's own artist, unlinked, without its plays or length")
        #expect(page.continuation == nil)
    }

    /// An album's rows can leave the artist out ("Keys to the Kingdom", "8.7M plays", "3:39"): the album's is theirs.
    @Test func albumRowWithoutItsArtist() throws {
        let row = try JSON(data: Data(#"""
        {"flexColumns": [
          {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": "Keys to the Kingdom"}]}}},
          {"musicResponsiveListItemFlexColumnRenderer": {"text": {}}},
          {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": "8.7M plays"}]}}}],
         "fixedColumns": [{"musicResponsiveListItemFixedColumnRenderer": {"text": {"runs": [{"text": "3:39"}]}}}],
         "playlistItemData": {"videoId": "f5gStEj_CYA"}}
        """#.utf8))
        guard case .track(let track)? = Pages.listItem(row, labelled: false) else { Issue.record("not a song"); return }
        #expect(track.artists.isEmpty, "not its plays or length")
        #expect(track.duration == 219)
    }

    @Test func playlist() throws {
        let id = "VLRDCLAK5uy_l9zGPtwEeIpwVXtBZ216yRhklsre5bbOM"
        let page = try #require(Pages.collection(try fixture("playlist_page"), browseID: id))
        #expect(page.title == "The Hits: '70s")
        #expect(page.subtitle == "Playlist • 2026")
        #expect(page.summary == "143 songs • 7+ hours")
        #expect(!page.isAlbum)
        #expect(page.tracks.map(\.title).first == "September")
        #expect(page.tracks[0].artists.map(\.name) == ["Earth, Wind & Fire"])
        #expect(page.continuation == "SCRUBBED_CONTINUATION_TOKEN")
        #expect(page.tracks.allSatisfy { $0.setVideoID != nil }, "each row is an entry, to move or take out")
        #expect(!page.isEditable && page.suggestions == nil, "YouTube Music's own playlist, not the account's")
    }

    @Test func artist() throws {
        let page = try #require(Pages.artist(try fixture("artist")))
        #expect(page.name == "Queen")
        #expect(page.banner.last?.width == 2432)
        #expect(page.portrait.first?.width == 544, "the square picture, not the banner")
        #expect(page.songsPlaylist == "VLOLAK5uy_k1shthGfZd9raDVyW94KdQI-Mv1zbvGsQ")
        #expect(page.radio == "RDEMbHaAxpOZhcVmmF6I3y0siA")
        #expect(page.shelves.first?.title == "Top songs")
        guard case .track(let song)? = page.shelves.first?.items.first else { Issue.record("not a song"); return }
        #expect(song.title == "Bohemian Rhapsody")
        #expect(song.album?.name == "A Night At The Opera")
        #expect(page.shelves.map(\.title).contains("Fans might also like"))
        #expect(page.audience == "137M monthly audience")
        #expect(page.channelID == "UCiMhD4jzUqG-IgPzUmmytRQ", "the channel to subscribe to, not the page's own id")
        #expect(page.subscribers == "19.2M")
        #expect(page.isSubscribed == false)
        #expect(page.bio?.hasPrefix("Queen are a British rock band") == true)
        #expect(page.views == "11,628,404,989 views")
        let videos = try #require(page.shelves.first { $0.title == "Videos" })
        #expect(videos.seeAll?.browseID == "VLOLAK5uy_nFWSox8t-k2hfaje-z548hiENz58GJYmk", "every video, as a playlist")
        #expect(page.shelves.first { $0.title == "Fans might also like" }?.seeAll == nil)
        #expect(Pages.artist(try fixture("album")) == nil)
        #expect(!page.isChannel)
    }

    /// A channel's page (Anjunadeep's, a label with a podcast): a banner header, Latest episodes first. An episode
    /// plays from its `onTap`, its length is in words, and it's credited to the channel, which it doesn't name.
    @Test func channel() throws {
        let page = try #require(Pages.artist(try fixture("channel")))
        #expect(page.name == "Anjunadeep")
        #expect(page.isChannel)
        #expect(page.banner.last?.width == 2560)
        #expect(page.subscribers == "1.13M")
        #expect(page.songsPlaylist == nil && page.radio == nil)
        #expect(page.shelves.map(\.title) == ["Latest episodes", "Podcasts", "Videos", "Playlists"])
        guard case .track(let episode)? = page.shelves.first?.items.first else { Issue.record("no episode"); return }
        #expect(episode.videoID == "5gEf7JqogHg")
        #expect(episode.title == "The Anjunadeep Edition 621 with Anyasa")
        #expect(episode.duration == 3720)
        #expect(episode.note == "11K views • Nov 26")
        #expect(episode.isVideo, "a 16:9 picture")
        #expect(episode.artists == [BrowseLink(name: "Anjunadeep", browseID: "UCbDgBFAketcO26wz-pR6OKA")])
        #expect(Pages.parseSpokenDuration("1 hr") == 3600)
        #expect(Pages.parseSpokenDuration("45 min") == 2700)
        #expect(Pages.parseSpokenDuration("Nov 26") == nil)
    }

    /// A podcast's page (`MPSP…`, the channel's Podcasts card): its episodes as its rows, credited to the channel its
    /// head names, as an album's songs to the album's artist.
    @Test func podcast() throws {
        let page = try #require(Pages.collection(try fixture("podcast"), browseID: "MPSPPLOftnzGIKwJB1h6ErEcFJTObuqqGNZPXI"))
        #expect(page.title == "The Anjunadeep Edition")
        #expect(page.tracks.map(\.videoID).first == "5gEf7JqogHg")
        #expect(page.tracks.count == 2)
        #expect(page.tracks.allSatisfy { $0.artists.map(\.name) == ["Anjunadeep"] })
        #expect(page.tracks.first?.duration == 3720)
    }

    @Test func explore() throws {
        let page = Pages.browse(try fixture("explore"))
        #expect(page.title == nil)
        let buttons = page.shelves[0].items.compactMap { if case .button(let b) = $0 { b } else { nil } }
        #expect(buttons.map(\.title) == ["New releases", "Charts", "Moods & genres"])
        #expect(buttons[1].browseID == "FEmusic_charts" && buttons[1].params != nil && buttons[1].icon == "TRENDING_UP")
        #expect(page.shelves[1].title == "Moods & genres")
        guard case .button(let chill) = page.shelves[1].items.first else { Issue.record("not a mood"); return }
        #expect(chill.title == "Chill" && chill.browseID == "FEmusic_moods_and_genres_category")
        #expect(chill.color == 4_288_988_671, "a mood has its colour")
        #expect(page.shelves.last?.title == "New music videos")
    }

    @Test func moodsAndGenres() throws {
        let page = Pages.browse(try fixture("moods_and_genres"))
        #expect(page.title == "Moods & genres")
        #expect(page.shelves.map(\.title) == ["Moods & moments", "Genres"])
        #expect(page.shelves.allSatisfy { $0.items.count == 4 })
    }

    @Test func chartsCountryMenu() throws {
        let raw = """
        {
          "header": { "musicHeaderRenderer": { "title": { "runs": [{ "text": "Charts" }] } } },
          "contents": {
            "singleColumnBrowseResultsRenderer": {
              "tabs": [{
                "tabRenderer": {
                  "content": {
                    "sectionListRenderer": {
                      "header": {
                        "musicSideAlignedItemRenderer": {
                          "startItems": [{
                            "musicSortFilterButtonRenderer": {
                              "menu": {
                                "musicMultiSelectMenuRenderer": {
                                  "options": [
                                    { "musicMultiSelectMenuItemRenderer": { "title": { "runs": [{ "text": "United States" }] }, "formItemEntityKey": "key_us" } },
                                    { "musicMultiSelectMenuItemRenderer": { "title": { "runs": [{ "text": "Global" }] }, "formItemEntityKey": "key_zz" } },
                                    { "musicMultiSelectMenuItemRenderer": { "title": { "runs": [{ "text": "Japan" }] }, "formItemEntityKey": "key_jp" } }
                                  ]
                                }
                              }
                            }
                          }]
                        }
                      },
                      "contents": []
                    }
                  }
                }
              }]
            }
          },
          "frameworkUpdates": {
            "entityBatchUpdate": {
              "mutations": [
                { "entityKey": "key_us", "payload": { "musicFormBooleanChoice": { "opaqueToken": "US", "selected": false } } },
                { "entityKey": "key_zz", "payload": { "musicFormBooleanChoice": { "opaqueToken": "ZZ", "selected": true } } },
                { "entityKey": "key_jp", "payload": { "musicFormBooleanChoice": { "opaqueToken": "JP", "selected": false } } }
              ]
            }
          }
        }
        """
        let json = try JSON(data: Data(raw.utf8))
        let page = Pages.browse(json)
        #expect(page.title == "Charts")
        #expect(page.countries.map(\.code) == ["ZZ", "US", "JP"])
        #expect(page.countries.first?.isSelected == true)
        #expect(page.countries.first?.name == "Global")
    }

    @Test func radio() throws {
        let tracks = Pages.radio(try fixture("radio"))
        #expect(tracks.count == 4)
        #expect(tracks[0].videoID == "fJ9rUzIMcZQ", "the song it's the radio of comes first")
        #expect(tracks[1].title == "We Are the Champions")
        #expect(tracks[1].artists.map(\.name) == ["Queen"])
        #expect(tracks[1].duration == 185)
        #expect(tracks.allSatisfy { !$0.thumbnails.isEmpty })
        #expect(Pages.radio(try fixture("home")).isEmpty)
        #expect(Pages.radioPage(try fixture("radio")).continuation == "SCRUBBED_CONTINUATION_TOKEN", "it goes on")
    }

    /// A radio's next page (`radio_continuation`: a real one, cut to three songs).
    @Test func radioGoesOn() throws {
        let page = Pages.radioContinued(try fixture("radio_continuation"))
        #expect(page.tracks.map(\.title) == ["Crazy Train", "Shadows in the Flame", "More Than a Feeling"])
        #expect(page.tracks.allSatisfy { !$0.artists.isEmpty && !$0.thumbnails.isEmpty })
        #expect(page.continuation == "SCRUBBED_NEXT_PAGE")
        #expect(Pages.radioContinued(try fixture("radio")).tracks.isEmpty, "a first page isn't a continuation")
    }

    @Test func notACollection() throws {
        #expect(Pages.collection(try fixture("home"), browseID: "VLx") == nil)
    }
}

@Suite struct Challenges {
    @Test func playerScripts() {
        let iframe = #"var scriptUrl = 'https:\/\/www.youtube.com\/s\/player\/05692067\/www-widgetapi.vflset\/www-widgetapi.js';"#
        #expect(ChallengeSolver.playerID(inIframeAPI: iframe) == "05692067")
        #expect(ChallengeSolver.playerID(inIframeAPI: "nothing here") == nil)
        #expect(ChallengeSolver.signatureTimestamp(in: "x={signatureTimestamp:20788,y:1}") == 20788)
        #expect(ChallengeSolver.signatureTimestamp(in: "sts: 20788001") == 20788001)
        #expect(ChallengeSolver.splitCache("20788\nvar a;\nvar b;")! == (20788, "var a;\nvar b;"))
        #expect(ChallengeSolver.splitCache("var a;") == nil)
    }

    @Test func cipheredURL() throws {
        let url = "https://rr1---sn-x.googlevideo.com/videoplayback?expire=1796591652&itag=140"
            + "&sparams=expire%2Citag%2Cn&n=nChallenge&c=WEB_REMIX"
        let cipher = "s=AB%3DCD&sp=sig&url=" + url.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        let link = try #require(ChallengedURL(format: ["itag": 140, "signatureCipher": .string(cipher)]))
        #expect(link.n == "nChallenge" && link.sig == "AB=CD" && link.sigParam == "sig")
        #expect(link.solved(["nChallenge": "nAnswer"]) == nil)
        let solved = try #require(link.solved(["nChallenge": "nAnswer", "AB=CD": "sig/Answer="]))
        #expect(solved.absoluteString == "https://rr1---sn-x.googlevideo.com/videoplayback?expire=1796591652"
            + "&itag=140&sparams=expire%2Citag%2Cn&n=nAnswer&c=WEB_REMIX&sig=sig%2FAnswer%3D")

        // A plain URL has only `n`.
        let plain = try #require(ChallengedURL(format: ["url": .string(url)]))
        #expect(plain.sig == nil)
        #expect(plain.solved(["nChallenge": "x"])?.absoluteString.contains("&n=x&") == true)
    }
}
