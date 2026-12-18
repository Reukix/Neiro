import SwiftUI
import UniformTypeIdentifiers
import YTMKit

/// Songs picked up anywhere in Neiro (a row, a card, the cover that's playing), to let go on one of the account's
/// playlists: its row in the sidebar, or its page. The drag never leaves the app, so it carries no data: the songs
/// wait here.
@MainActor enum SongDrag {
    static let type = UTType(exportedAs: "dev.neiro.macos.songs")
    /// The songs on the pointer.
    private(set) static var carried: [Track] = []
    /// The playlist they're being dragged out of: letting go on it again does nothing.
    private(set) static var from: String?
    /// The Up Next row they're being dragged out of, which may also be let go in Up Next, somewhere else.
    private(set) static var queued: QueueItem.ID?

    /// `moves`: rows of the account's own playlist, which may also be let go in it, somewhere else.
    static func provider(_ songs: [Track], from playlist: String?, moves: Bool,
                         queued item: QueueItem.ID? = nil) -> NSItemProvider {
        carried = songs
        from = playlist
        queued = item
        let provider = NSItemProvider()
        for type in moves ? [type, PlaylistRowDrop.type] : [type] {
            provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { load in
                load(Data(), nil)
                return nil
            }
        }
        return provider
    }
}

extension View {
    /// Drags `songs()`: the song under the pointer first, then any others chosen with it. `from` is the playlist
    /// they're in, if it's the account's own; `moves`, that they can move in it; `queued`, the Up Next row it is.
    func songDrag(from playlist: String? = nil, moves: Bool = false, queued: QueueItem.ID? = nil,
                  preview: [Track]? = nil, _ songs: @escaping () -> [Track]) -> some View {
        onDrag {
            SongDrag.provider(songs(), from: playlist, moves: moves, queued: queued)
        } preview: {
            let going = preview ?? (SongDrag.carried.isEmpty ? songs() : SongDrag.carried)
            if let first = going.first { SongDragPreview(track: first, count: going.count) }
        }
    }
}
