import Foundation

/// The signed-in account's library pages, by the `browse` id each is read from.
public enum LibrarySection: String, Sendable, Hashable {
    /// Saved albums.
    case albums = "FEmusic_liked_albums"
    /// Artists the library has songs by.
    case artists = "FEmusic_library_corpus_track_artists"
    /// The account's playlists and the ones it saved, Liked Music among them.
    case playlists = "FEmusic_liked_playlists"
}

/// A library page's cards, a page at a time, and the orders it can be sorted in.
public struct LibraryPage: Sendable, Hashable {
    /// Albums, subtitled "Artist · Year" as the Library shows them; artists, subtitled with their
    /// song count ("80 songs") and opening their artist page; or playlists.
    public let items: [ShelfItem]
    /// The Sort by menu's choices ("Recently saved", "A to Z", …); empty on continuation pages.
    public let sorts: [LibrarySort]
    /// Which of `sorts` the page is in.
    public let sort: LibrarySort?
    /// Pass to `library(continuation:)` for more; nil at the end.
    public let continuation: String?
}

/// One of a library page's orders: `library(_:sort:)` loads the page in it.
public struct LibrarySort: Sendable, Hashable {
    public let title: String
    /// The continuation the Sort by menu reloads the page with (`browseSectionListReloadEndpoint`).
    let token: String
}
