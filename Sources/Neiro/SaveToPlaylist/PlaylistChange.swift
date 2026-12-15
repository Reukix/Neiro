import Foundation

/// Songs saved to a playlist, taken out of one, or found there already, or a queue saved as a new one: what the
/// main window's banner shows.
struct PlaylistChange: Identifiable, Equatable {
    /// `gone`: a page YouTube Music no longer has, named by `playlist`, its cover `art`.
    enum Kind { case added, removed, alreadyIn, saved, gone }

    let id = UUID()
    let kind: Kind
    /// Never empty; the banner shows the first one's cover.
    let songs: [QueueItem]
    let playlist: String
    var art: URL?

    /// Only an add or a remove can be taken back: songs that were there already weren't one, and a saved queue
    /// is its own playlist.
    var canUndo: Bool { kind == .added || kind == .removed }

    /// "4 songs", inflected for the language.
    var count: String {
        String(AttributedString(localized: "^[\(songs.count) song](inflect: true)").characters)
    }

    /// "Added to Night Drive", "Added 4 songs to Night Drive", for VoiceOver.
    var announcement: String {
        switch kind {
        case .added where songs.count > 1: String(localized: "Added \(count) to \(playlist)")
        case .added: String(localized: "Added to \(playlist)")
        case .removed where songs.count > 1: String(localized: "Removed \(count) from \(playlist)")
        case .removed: String(localized: "Removed from \(playlist)")
        case .alreadyIn: String(localized: "Already in \(playlist)")
        case .saved: String(localized: "Saved \(count) to \(playlist)")
        case .gone: String(localized: "\(playlist) is no longer on YouTube Music")
        }
    }
}
