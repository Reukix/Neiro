import Foundation

extension YTMClient {
    /// One of the account's library pages, in YouTube Music's order or in `sort` (one of its `sorts`).
    public func library(_ section: LibrarySection, sort: LibrarySort? = nil) async throws -> LibraryPage {
        guard auth != nil else { throw YTMError.signedOut }
        // A sort reloads the page through a continuation of its own, as music.youtube.com's menu does.
        // It isn't saved: the page opens in YouTube Music's order again next time.
        let body: [String: JSON] = if let sort {
            ["continuation": .string(sort.token)]
        } else {
            ["browseId": .string(section.rawValue)]
        }
        return Pages.library(try await call("browse", body))
    }

    /// More of a library page, from `LibraryPage.continuation`.
    public func library(continuation: String) async throws -> LibraryPage {
        Pages.library(try await call("browse", ["continuation": .string(continuation)]))
    }

    /// The account's playlists, every page of them, Liked Music (`VLLM`) among them.
    public func playlists() async throws -> [PlaylistCard] {
        var page = try await library(.playlists)
        var items = page.items
        // ponytail: up to 50 pages, as likedSongs(); page on demand if libraries get bigger.
        for _ in 1..<50 {
            guard let token = page.continuation else { break }
            page = try await library(continuation: token)
            items += page.items
        }
        return items.compactMap { if case .playlist(let p) = $0 { p } else { nil } }
    }
}

/// The signed-in library: saved albums, the artists it has songs by, playlists.
extension Pages {
    /// A library page; the page re-sorted (a `sectionListContinuation`); or more of it (a grid's or a
    /// list's continuation). Albums and playlists come as a grid of cards, artists as a list of rows.
    /// Playlists' New playlist card opens no page, so it's skipped.
    static func library(_ v: JSON) -> LibraryPage {
        let more = v["continuationContents"]
        let tab = v["contents"]["singleColumnBrowseResultsRenderer"]["tabs"][0]["tabRenderer"]
        let sorted = more["sectionListContinuation"]
        let list = sorted.isNull ? tab["content"]["sectionListRenderer"] : sorted
        let section = list["contents"][0]
        let shelf = [section["gridRenderer"], section["musicShelfRenderer"],
                     more["gridContinuation"], more["musicShelfContinuation"]].first { !$0.isNull } ?? .null
        let items = (shelf["items"].array + shelf["contents"].array).compactMap(libraryItem)
        let button = list["header"]["musicSideAlignedItemRenderer"]["endItems"][0]["musicSortFilterButtonRenderer"]
        let sorts = button["menu"]["musicMultiSelectMenuRenderer"]["options"].array.compactMap(sortOption)
        let current = text(button["title"])
        return LibraryPage(items: items, sorts: sorts, sort: sorts.first { $0.title == current },
                           continuation: nextToken(shelf))
    }

    /// A library card: an album as the Library shows it; a playlist editable when its menu offers
    /// Edit playlist (`playlistEditorEndpoint`), which YouTube Music puts only on the account's own.
    static func libraryItem(_ v: JSON) -> ShelfItem? {
        guard let card = item(v, labelled: false) else { return nil }
        guard case .playlist(var playlist) = card else { return libraryAlbum(card) }
        playlist.isEditable = v["musicTwoRowItemRenderer"]["menu"].first("playlistEditorEndpoint") != nil
        return .playlist(playlist)
    }

    /// A Sort by choice: its title, and the reload its command makes.
    static func sortOption(_ option: JSON) -> LibrarySort? {
        let r = option["musicMultiSelectMenuItemRenderer"]
        let commands = r["selectedCommand"]["commandExecutorCommand"]["commands"].array
        let token = commands.lazy.compactMap {
            $0["browseSectionListReloadEndpoint"]["continuation"]["reloadContinuationData"]["continuation"].string
        }.first
        guard let title = text(r["title"]), let token else { return nil }
        return LibrarySort(title: title, token: token)
    }

    /// An album as the Library shows it, without what it is: "Album • Queen • 1975" → "Queen · 1975".
    static func libraryAlbum(_ item: ShelfItem) -> ShelfItem {
        guard case .album(let a) = item else { return item }
        let subtitle = a.subtitle.components(separatedBy: " • ").dropFirst().joined(separator: " · ")
        return .album(AlbumCard(browseID: a.browseID, title: a.title, subtitle: subtitle, artists: a.artists,
                                thumbnails: a.thumbnails, isExplicit: a.isExplicit))
    }
}
