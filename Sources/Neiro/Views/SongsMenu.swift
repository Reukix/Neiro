import AppKit
import SwiftUI
import YTMKit

/// The song menu for several rows chosen at once, as in the design: queue them, add them to a playlist,
/// download them, copy their links.
struct SongsMenu: View {
    let tracks: [Track]
    @Environment(Player.self) private var player
    @Environment(Account.self) private var account
    @Environment(Downloads.self) private var downloads
    @Environment(\.playlistRowShaping) private var shaping

    var body: some View {
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward", action: playNext)
        Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward", action: addToQueue)
        Divider()
        if let shaping {
            PlaylistMoveItems(shaping: shaping)
            Divider()
        }
        if account.isSignedIn { AddToPlaylistMenu(tracks: tracks) }
        let downloaded = tracks.allSatisfy { downloads.contains($0.videoID) }
        Button(downloaded ? "Remove Downloads" : "Download",
               systemImage: downloaded ? "trash" : "arrow.down.circle", action: toggleDownloads)
        Divider()
        Button("Copy Links", systemImage: "link", action: copyLinks)
        if let shaping {
            Divider()
            PlaylistRemoveItem(shaping: shaping)
        }
    }

    private func playNext() { player.playNext(tracks.map(QueueItem.init)) }
    private func addToQueue() { player.addToQueue(tracks.map(QueueItem.init)) }

    /// Downloads those not downloaded yet; when they all are, removes them.
    private func toggleDownloads() {
        if tracks.allSatisfy({ downloads.contains($0.videoID) }) {
            tracks.forEach { downloads.remove(videoID: $0.videoID) }
        } else {
            for track in tracks { downloads.download(track) }   // one already here stays as it is
        }
    }

    /// One link a line.
    private func copyLinks() {
        let links = tracks.map { "https://music.youtube.com/watch?v=\($0.videoID)" }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(links.joined(separator: "\n"), forType: .string)
    }
}
