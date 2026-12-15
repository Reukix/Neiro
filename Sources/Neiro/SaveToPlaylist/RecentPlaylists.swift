import YTMKit

/// The account's playlists used for saving, most recent first, by browse id.
struct RecentPlaylists: Equatable {
    /// More than the three shown, so one deleted or no longer the account's leaves another in its place.
    static let kept = 10
    private(set) var ids: [String] = []

    init(_ ids: [String] = []) { self.ids = Array(ids.prefix(Self.kept)) }

    /// `browseID` goes first, once.
    mutating func use(_ browseID: String) {
        ids = Array(([browseID] + ids.filter { $0 != browseID }).prefix(Self.kept))
    }

    /// Up to `shown` of `own` used most recently, then the rest of `own` as YouTube Music lists them.
    func split(_ own: [PlaylistCard], shown: Int = 3) -> (recent: [PlaylistCard], rest: [PlaylistCard]) {
        let recent = Array(ids.lazy.compactMap { id in own.first { $0.browseID == id } }.prefix(shown))
        return (recent, own.filter { !recent.contains($0) })
    }
}
