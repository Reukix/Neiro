import Foundation

/// The pages a card or a button opens: albums, playlists, Explore's, artists.
extension Pages {
    /// What YouTube Music answers for a playlist, album or artist it no longer has: no page at all, only a note
    /// not to index it.
    static func isGone(_ v: JSON) -> Bool {
        v["contents"].isNull && v["header"].isNull
            && v["microformat"]["microformatDataRenderer"]["noindex"].bool == true
    }

    /// An album's or a playlist's page: the head (`musicResponsiveHeaderRenderer`, wrapped in an
    /// editable header on the account's own playlists) and the first songs. An album's rows carry
    /// no cover or album of their own: they get the album's.
    static func collection(_ v: JSON, browseID: String) -> CollectionPage? {
        let tab = v["contents"]["twoColumnBrowseResultsRenderer"]["tabs"][0]["tabRenderer"]
        let head = tab["content"]["sectionListRenderer"]["contents"][0]
        let editable = head["musicEditablePlaylistDetailHeaderRenderer"]["header"]["musicResponsiveHeaderRenderer"]
        let h = editable.isNull ? head["musicResponsiveHeaderRenderer"] : editable
        guard let title = text(h["title"]) else { return nil }
        let thumbs = thumbnails(h["thumbnail"])
        let artists = artistLinks(h["straplineTextOne"]["runs"].array)
        let isAlbum = browseID.hasPrefix("MPRE")
        var (tracks, token) = playlist(v)
        if isAlbum {
            tracks = tracks.map { t in
                var updated = Track(videoID: t.videoID, title: t.title, artists: t.artists.isEmpty ? artists : t.artists,
                                    album: t.album ?? BrowseLink(name: title, browseID: browseID), duration: t.duration,
                                    thumbnails: t.thumbnails.isEmpty ? thumbs : t.thumbnails, isExplicit: t.isExplicit,
                                    isVideo: t.isVideo)
                updated.setVideoID = t.setVideoID
                updated.note = t.note
                updated.plays = t.plays
                return updated
            }
        } else if browseID.hasPrefix("MPSP") {   // a podcast's episodes don't name its channel: its head does
            tracks = tracks.map { episode in
                var episode = episode
                if episode.artists.isEmpty { episode.artists = artists }
                return episode
            }
        }
        var page = CollectionPage(title: title, subtitle: text(h["subtitle"]) ?? "", artists: artists,
                                  summary: text(h["secondSubtitle"]), thumbnails: thumbs, isAlbum: isAlbum,
                                  tracks: tracks, continuation: token)
        page.description = text(h["description"]["musicDescriptionShelfRenderer"]["description"])
        // The account's own: an edit header, with who sees it. Its suggestions are the second column's next part.
        let own = head["musicEditablePlaylistDetailHeaderRenderer"]["editHeader"]["musicPlaylistEditHeaderRenderer"]
        if !own.isNull {
            page.isEditable = true
            page.privacy = own["privacy"].string.flatMap(PlaylistPrivacy.init)
            page.description = page.description ?? text(own["description"])
            let second = v["contents"]["twoColumnBrowseResultsRenderer"]["secondaryContents"]["sectionListRenderer"]
            page.suggestions = second["continuations"][0]["nextContinuationData"]["continuation"].string
            let shelf = second["contents"][0]["musicPlaylistShelfRenderer"]
            let shelfHeader = shelf["header"]["musicSideAlignedItemRenderer"]
            let headerItems = shelfHeader["startItems"].array + shelfHeader["endItems"].array
            let menu = headerItems.lazy.map { $0["sortFilterSubMenuRenderer"] }.first { !$0.isNull } ?? .null
            page.sorts = menu["subMenuItems"].array.compactMap(playlistSort)
        }
        return page
    }

    /// A Sort menu item: Manual ordering is the playlist's video order 0.
    static func playlistSort(_ item: JSON) -> PlaylistSort? {
        guard let title = item["title"].string,
              let edit = item["serviceEndpoint"]["playlistEditEndpoint"].object else { return nil }
        let action = item["serviceEndpoint"]["playlistEditEndpoint"]["actions"][0]
        return PlaylistSort(title: title, isSelected: item["selected"].bool == true,
                            isManual: action["action"].string == "ACTION_SET_PLAYLIST_VIDEO_ORDER"
                                && action["playlistVideoOrder"].int == 0,
                            edit: edit)
    }

    /// Explore and the pages its buttons open: shelves under an optional heading.
    static func browse(_ v: JSON) -> BrowsePage {
        let tab = v["contents"]["singleColumnBrowseResultsRenderer"]["tabs"][0]["tabRenderer"]
        let sectionList = tab["content"]["sectionListRenderer"]
        return BrowsePage(
            title: text(v["header"]["musicHeaderRenderer"]["title"]),
            shelves: shelves(sectionList["contents"]),
            countries: chartCountries(v, sectionList: sectionList)
        )
    }

    /// Parses selectable region options on `FEmusic_charts` from the sort/filter menu + entity mutations.
    private static func chartCountries(_ v: JSON, sectionList: JSON) -> [ChartCountry] {
        var choices: [String: (code: String, isSelected: Bool)] = [:]
        for mutation in v["frameworkUpdates"]["entityBatchUpdate"]["mutations"].array {
            guard let key = mutation["entityKey"].string else { continue }
            let choice = mutation["payload"]["musicFormBooleanChoice"]
            if let token = choice["opaqueToken"].string, !token.isEmpty {
                choices[key] = (token, choice["selected"].bool == true)
            }
        }

        let headerItems = sectionList["header"]["musicSideAlignedItemRenderer"]["startItems"].array
            + sectionList["header"]["musicSideAlignedItemRenderer"]["endItems"].array
        var result: [ChartCountry] = []
        var seen = Set<String>()

        for item in headerItems {
            let options = item["musicSortFilterButtonRenderer"]["menu"]["musicMultiSelectMenuRenderer"]["options"].array
            for option in options {
                let r = option["musicMultiSelectMenuItemRenderer"]
                guard let name = text(r["title"]), !name.isEmpty else { continue }
                let entityKey = r["formItemEntityKey"].string
                let choice = entityKey.flatMap { choices[$0] }
                let commandCode = r["selectedCommand"]["commandExecutorCommand"]["commands"].array.lazy
                    .compactMap { $0["browseSectionListReloadEndpoint"]["continuation"]["reloadContinuationData"]["continuation"].string }
                    .first
                let code = choice?.code ?? r["selectedCommand"]["browseEndpoint"]["formData"]["selectedValues"][0].string
                if let code, !code.isEmpty, seen.insert(code).inserted {
                    result.append(ChartCountry(code: code, name: name, isSelected: choice?.isSelected == true))
                }
                _ = commandCode
            }

            let entries = item["dropdownRenderer"]["entries"].array
            for entry in entries {
                let d = entry["dropdownItemRenderer"]
                guard let name = text(d["label"]), !name.isEmpty else { continue }
                if let code = d["onSelectCommand"]["browseEndpoint"]["formData"]["selectedValues"][0].string,
                   !code.isEmpty,
                   seen.insert(code).inserted {
                    result.append(ChartCountry(code: code, name: name, isSelected: d["isSelected"].bool == true))
                }
            }
        }

        // Keep Global ("ZZ") first when available so it's immediately reachable.
        if let globalIdx = result.firstIndex(where: { $0.code == "ZZ" }), globalIdx > 0 {
            let global = result.remove(at: globalIdx)
            result.insert(global, at: 0)
        }
        return result
    }

    /// An artist's page: an immersive header (a wide banner), or a visual one on smaller artists
    /// (with a square picture of its own); the square picture is also the page's microformat one.
    static func artist(_ v: JSON) -> ArtistPage? {
        let immersive = v["header"]["musicImmersiveHeaderRenderer"]
        let h = immersive.isNull ? v["header"]["musicVisualHeaderRenderer"] : immersive
        guard let name = text(h["title"]) else { return nil }
        let tab = v["contents"]["singleColumnBrowseResultsRenderer"]["tabs"][0]["tabRenderer"]
        let contents = tab["content"]["sectionListRenderer"]["contents"]
        let square = thumbnailList(v["microformat"]["microformatDataRenderer"]["thumbnail"]["thumbnails"])
        let songs = contents.array.lazy
            .compactMap { $0["musicShelfRenderer"]["bottomEndpoint"]["browseEndpoint"]["browseId"].string }.first
        let subscribe = h["subscriptionButton"]["subscribeButtonRenderer"]
        let about = contents.array.lazy.map { $0["musicDescriptionShelfRenderer"] }.first { !$0.isNull }
        // Episodes don't say whose they are: this page's.
        let own = [BrowseLink(name: name, browseID: subscribe["channelId"].string)]
        let shelves = shelves(contents).map { shelf in
            Shelf(title: shelf.title, items: shelf.items.map { item in
                guard case .track(var track) = item, track.artists.isEmpty else { return item }
                track.artists = own
                return .track(track)
            }, seeAll: shelf.seeAll)
        }
        let radio = h["startRadioButton"]["buttonRenderer"]["navigationEndpoint"]["watchEndpoint"]["playlistId"]
        return ArtistPage(name: name, banner: thumbnails(h["thumbnail"]),
                          portrait: square.isEmpty ? thumbnails(h["foregroundThumbnail"]) : square,
                          shelves: shelves, songsPlaylist: songs,
                          radio: radio.string,
                          audience: text(h["monthlyListenerCount"]), channelID: subscribe["channelId"].string,
                          subscribers: text(subscribe["subscriberCountText"]),
                          isSubscribed: subscribe["subscribed"].bool ?? false,
                          bio: text(h["description"]) ?? about.flatMap { text($0["description"]) },
                          views: about.flatMap { text($0["subheader"]) }, isChannel: immersive.isNull)
    }

    /// A radio's songs: `next`'s queue panel (an item may come wrapped with its other version).
    /// When `audioOnly` is true, strips videos if songs are also present (YouTube Music's audio-only radio);
    /// when false (e.g. opening an explicit video/playlist link), keeps all items including videos.
    static func radio(_ v: JSON, audioOnly: Bool = true) -> [Track] { radioPage(v, audioOnly: audioOnly).tracks }

    /// A radio's first page, and the way to its next (`nextRadioContinuationData`).
    static func radioPage(_ v: JSON, audioOnly: Bool = true) -> RadioPage {
        let tabbed = v["contents"]["singleColumnMusicWatchNextResultsRenderer"]["tabbedRenderer"]
        let tab = tabbed["watchNextTabbedResultsRenderer"]["tabs"][0]["tabRenderer"]
        return radioPanel(tab["content"]["musicQueueRenderer"]["content"]["playlistPanelRenderer"], audioOnly: audioOnly)
    }

    /// A radio's next page: `next` with its continuation.
    static func radioContinued(_ v: JSON) -> RadioPage {
        radioPanel(v["continuationContents"]["playlistPanelContinuation"])
    }

    private static func radioPanel(_ panel: JSON, audioOnly: Bool = true) -> RadioPage {
        let tracks = panel["contents"].array
            .compactMap { item -> Track? in
                let wrapped = item["playlistPanelVideoWrapperRenderer"]["primaryRenderer"]["playlistPanelVideoRenderer"]
                let r = wrapped.isNull ? item["playlistPanelVideoRenderer"] : wrapped
                guard let videoID = r["videoId"].string, let title = text(r["title"]) else { return nil }
                let detail = r["longBylineText"]["runs"].array + r["lengthText"]["runs"].array
                return track(videoID, title: title, detail: detail,
                             labelled: false, thumbnails: thumbnailList(r["thumbnail"]["thumbnails"]),
                             explicit: isExplicit(r["badges"]), watch: r["navigationEndpoint"]["watchEndpoint"])
            }
        let filtered = audioOnly ? tracks.filter { !$0.isVideo } : tracks
        return RadioPage(tracks: filtered.isEmpty ? tracks : filtered,
                         continuation: panel["continuations"][0]["nextRadioContinuationData"]["continuation"].string)
    }
}
