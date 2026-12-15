import SwiftUI
import YTMKit

extension EnvironmentValues {
    /// The main window's New Playlist sheet: setting it opens the sheet.
    @Entry var newPlaylist: Binding<NewPlaylistRequest?>?
}

extension FocusedValues {
    /// The main window's New Playlist sheet, for File ▸ New Playlist… (⌘N) and Controls ▸ Save Queue as Playlist….
    @Entry var newPlaylist: Binding<NewPlaylistRequest?>?
}

/// What the New Playlist sheet makes: an empty playlist, which opens (⌘N, the sidebar's +); one with songs in
/// it (a song menu's New Playlist…); or one with the queue's songs, which opens (Save Queue as Playlist…).
struct NewPlaylistRequest: Identifiable {
    /// YouTube Music's most songs in a playlist.
    static let mostSongs = 5000

    let id = UUID()
    var songs: [QueueItem] = []
    /// The title the sheet starts with.
    var title = ""
    var isQueue = false

    /// Every song in the queue, each once, in its order, titled as the queue is ("Playing from …").
    /// ponytail: a queue past 5,000 songs is cut there, as one playlist holds no more; ytm-rs splits it.
    static func queue(_ items: [QueueItem], source: String?) -> NewPlaylistRequest {
        NewPlaylistRequest(songs: Array(items.uniqued(by: \.videoID).prefix(mostSongs)), title: source ?? "",
                           isQueue: true)
    }
}
