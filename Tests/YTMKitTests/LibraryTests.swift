import Foundation
import Testing
@testable import YTMKit

/// The signed-in library pages, against real responses scrubbed of the account's library: names,
/// ids and pictures replaced, lists cut to a few items.
@Suite struct LibraryParsing {
    @Test func albums() throws {
        let page = Pages.library(try fixture("library_albums"))
        #expect(page.sorts.map(\.title) == ["Recently saved", "A to Z", "Z to A"])
        #expect(page.sort?.title == "Recently saved")
        #expect(page.sorts[1].token == "4qmFsgIoEhRGRW11c2ljX2xpa2VkX2FsYnVtcxoQZ2dNR0tnUUlBUkFBb0FZQg%3D%3D")
        #expect(page.continuation == nil)
        #expect(page.items.count == 3)
        guard case .album(let album) = page.items.first else { Issue.record("not an album"); return }
        #expect(album.browseID == "MPREb_fixture1")
        #expect(album.title == "Album One")
        #expect(album.subtitle == "Artist One · 2001", "the kind goes; the rest is joined as the Library shows it")
        #expect(album.artists == [BrowseLink(name: "Artist One", browseID: "UCfixture1")])
        #expect(!album.thumbnails.isEmpty)
    }

    /// A Sort by choice's reload: the page again, as a `sectionListContinuation`, in its new order.
    @Test func sorted() throws {
        let page = Pages.library(try fixture("library_albums_sorted"))
        #expect(page.sort?.title == "A to Z")
        #expect(page.sorts.count == 3)
        #expect(page.items.map(\.albumTitle) == ["Album One", "Album Two"])
    }

    @Test func artists() throws {
        let page = Pages.library(try fixture("library_artists"))
        #expect(page.sorts.map(\.title) == ["Recently saved", "A to Z", "Z to A", "Most songs"])
        #expect(page.sort?.title == "Most songs")
        #expect(page.continuation == "SCRUBBED_CONTINUATION_TOKEN")
        #expect(page.items.count == 3)
        guard case .artist(let artist) = page.items.first else { Issue.record("not an artist"); return }
        #expect(artist.browseID == "UCfixture1", "the library's page of them (MPLAUC…) gives way to theirs")
        #expect(artist.name == "Artist One")
        #expect(artist.subtitle == "10 songs")
        #expect(!artist.thumbnails.isEmpty)

        let more = Pages.library(try fixture("library_artists_continuation"))
        #expect(more.items.count == 2)
        #expect(more.sorts.isEmpty)
        #expect(more.continuation == "SCRUBBED_CONTINUATION_TOKEN")
    }

    @Test func playlists() throws {
        let page = Pages.library(try fixture("library_playlists"))
        let ids = page.items.compactMap { item -> String? in if case .playlist(let p) = item { p.browseID } else { nil } }
        #expect(ids == ["VLLM", "VLPLfixture1", "VLPLfixture2"], "New playlist opens no page: skipped")
        #expect(page.continuation == "SCRUBBED_CONTINUATION_TOKEN")
        guard case .playlist(let mine) = page.items[1] else { Issue.record("not a playlist"); return }
        #expect(mine.title == "Playlist One")
        #expect(mine.subtitle == "Owner One • 10 songs")

        let more = Pages.library(try fixture("library_playlists_continuation"))
        #expect(more.items.count == 2)
        #expect(more.continuation == "SCRUBBED_CONTINUATION_TOKEN")
    }
}

private extension ShelfItem {
    var albumTitle: String? { if case .album(let a) = self { a.title } else { nil } }
}
