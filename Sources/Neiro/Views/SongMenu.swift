import AppKit
import SwiftUI
import YTMKit

/// A song's menu, on right-click and behind "…", in the design's order: queue it, start its radio,
/// like, dislike, add it to a playlist or download it, go to its artist or album, copy or share its link.
struct SongMenu: View {
    let track: Track
    var showsPlayNext = true
    var showsAddToQueue = true
    var showsRating = true
    @Environment(Player.self) private var player
    @Environment(Account.self) private var account
    @Environment(Downloads.self) private var downloads
    @Environment(\.page) private var page
    @Environment(\.showsNowPlaying) private var showsNowPlaying
    @Environment(\.playlistRowShaping) private var shaping

    var body: some View {
        if showsPlayNext {
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward", action: playNext)
        }
        if showsAddToQueue {
            Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward", action: addToQueue)
        }
        Button("Start Radio", systemImage: "dot.radiowaves.left.and.right", action: startRadio)
        Divider()
        if let shaping {
            PlaylistMoveItems(shaping: shaping)
            Divider()
        }
        if account.isSignedIn {
            if showsRating {
                let liked = account.likedIDs.contains(track.videoID)
                Button(liked ? "Remove from Liked Songs" : "Like",
                       systemImage: liked ? "hand.thumbsup.slash" : "hand.thumbsup", action: toggleLike)
                Button("Dislike", systemImage: "hand.thumbsdown", action: dislike)
            }
            AddToPlaylistMenu(tracks: [track])
        }
        let downloaded = downloads.contains(track.videoID)
        Button(downloaded ? "Remove Download" : "Download",
               systemImage: downloaded ? "trash" : "arrow.down.circle", action: toggleDownload)
        Divider()
        // Not in the Mini Player: it has no page to go to.
        if page != nil, artistID != nil {
            Button("Go to Artist", systemImage: "music.microphone", action: goToArtist)
        }
        if page != nil, track.album?.browseID != nil {
            Button("Go to Album", systemImage: "square.stack", action: goToAlbum)
        }
        Divider()
        Button("Copy Link", systemImage: "link", action: copyLink)
        ShareLink(item: link) { Text("Share…") }
        if let shaping {
            Divider()
            PlaylistRemoveItem(shaping: shaping)
        }
    }

    private var link: URL { URL(string: "https://music.youtube.com/watch?v=\(track.videoID)")! }
    private var artistID: String? { track.artists.lazy.compactMap(\.browseID).first }

    private func playNext() { player.playNext([QueueItem(track)]) }
    private func addToQueue() { player.addToQueue([QueueItem(track)]) }
    private func startRadio() { Task { await player.playRadio(from: QueueItem(track)) } }

    private func toggleLike() {
        let liked = account.likedIDs.contains(track.videoID)
        Task { await account.setLiked(!liked, videoID: track.videoID) }
    }

    /// As YouTube Music does: a disliked song that's playing is skipped at once.
    private func dislike() {
        if player.current?.videoID == track.videoID { player.next() }
        Task { await account.rate(track.videoID, .dislike) }
    }

    private func toggleDownload() {
        if downloads.contains(track.videoID) {
            downloads.remove(videoID: track.videoID)
        } else {
            downloads.download(track)
        }
    }

    private func goToArtist() {
        if let artistID { open(.artist(artistID)) }
    }

    private func goToAlbum() {
        if let album = track.album?.browseID { open(.collection(album)) }
    }

    /// A page, with Now Playing (its Related tab) stepping aside for it.
    private func open(_ target: SidebarItem) {
        showsNowPlaying?.wrappedValue = false
        page?.wrappedValue = target
    }

    private func copyLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link.absoluteString, forType: .string)
    }
}
