import YTMKit

extension PlaylistCard {
    /// Its id without "VL", as `playlists(holding:)` gives them.
    var playlistID: String { String(browseID.trimmingPrefix("VL")) }

    /// The count its subtitle gives ("Owner • 10 songs"); nil where it gives none.
    var songCount: Int? {
        subtitle.firstMatch(of: /([\d,.]+) songs?\b/).flatMap { Int($0.1.filter(\.isNumber)) }
    }
}
