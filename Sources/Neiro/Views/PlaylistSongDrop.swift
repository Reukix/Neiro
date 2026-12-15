import SwiftUI
import YTMKit

/// Songs let go on one of the account's playlists, as a whole: its sidebar row, or its page while it has no songs.
/// `take` puts them in; `link`, if given, takes a link dragged in from outside Neiro; `target` says which playlist
/// they're over, for its highlight.
struct PlaylistSongDrop: DropDelegate {
    /// Nil: a page that isn't one of the account's playlists, which takes nothing.
    let playlist: PlaylistCard?
    @Binding var target: String?
    let take: ([Track]) -> Void
    var link: (@MainActor (URL) -> Void)?

    func validateDrop(info: DropInfo) -> Bool {
        guard let playlist, playlist.isEditable else { return false }
        if link != nil, !info.hasItemsConforming(to: [SongDrag.type]) { return info.hasItemsConforming(to: [.url]) }
        guard info.hasItemsConforming(to: [SongDrag.type]) else { return false }
        guard SongDrag.from != playlist.browseID else {
            devLog("drop: refused, the songs came from \(playlist.browseID)")
            return false
        }
        return true
    }

    func dropEntered(info: DropInfo) { target = playlist?.browseID }

    func dropExited(info: DropInfo) {
        if target == playlist?.browseID { target = nil }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }

    func performDrop(info: DropInfo) -> Bool {
        target = nil
        if info.hasItemsConforming(to: [SongDrag.type]) {
            take(SongDrag.carried)
            return true
        }
        guard let link, let provider = info.itemProviders(for: [.url]).first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in link(url) }
        }
        return true
    }
}
