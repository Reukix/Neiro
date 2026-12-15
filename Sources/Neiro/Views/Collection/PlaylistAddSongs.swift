import SwiftUI
import YTMKit

/// Under the account's own playlist: a search of YouTube Music's songs, and the songs it suggests for the playlist
/// (from the song that's playing, while the playlist has nothing to go on), each a click from going in.
struct PlaylistAddSongs: View {
    let songs: PlaylistSongs
    let playlist: PlaylistCard
    /// The page's token for its suggestions.
    let suggestions: String?
    var focus: FocusState<Bool>.Binding
    @Environment(Account.self) private var account
    @Environment(Player.self) private var player
    @State private var query = ""
    @State private var results: [Track] = []
    @State private var suggested: [Track] = []
    @State private var refresh: String?
    /// The playing song the suggestions come from, for an empty playlist.
    @State private var seed: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            searchField
            if query.isEmpty {
                suggestionsHeading.padding(.top, 6)
                rows(suggested)
            } else {
                rows(results)
            }
        }
        // Once per playlist: the page loads again after each song added, and the list shouldn't move under the pointer.
        .task(id: playlist.browseID) { await suggest(from: suggestions) }
        .task(id: query) { await search() }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Add songs", text: $query, prompt: Text("Add songs: search YouTube Music"))
                .textFieldStyle(.plain)
                .focused(focus)
                .onExitCommand { query = "" }
        }
        .padding(.horizontal, 10)
        .frame(width: 440, height: 28)
        .background(.fill.tertiary, in: .capsule)
    }

    private var suggestionsHeading: some View {
        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Suggestions").font(.title3.bold())
                Text(seed.map { "Because you’re playing \($0)" }
                     ?? String(localized: "Based on the songs in this playlist"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let refresh {
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await suggest(from: refresh) } }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
        }
    }

    private func rows(_ tracks: [Track]) -> some View {
        VStack(spacing: 0) {
            ForEach(tracks, id: \.videoID) { track in
                PlaylistSuggestionRow(track: track, isAdded: isAdded(track)) { toggle(track) }
            }
        }
    }

    private func isAdded(_ track: Track) -> Bool {
        songs.tracks.contains { $0.videoID == track.videoID } || account.saver.holds(track.videoID, playlist)
    }

    /// In it: out again, that entry alone (once the playlist can be shaped). Not in it: in, at the end, with the
    /// saver's banner and Undo.
    private func toggle(_ track: Track) {
        if let entry = songs.tracks.first(where: { $0.videoID == track.videoID }) {
            songs.remove([entry])
        } else if songs.canShape {
            songs.add([track], before: nil)   // in the table at once
        } else if !isAdded(track) {
            let saver = account.saver, playlist = self.playlist
            Task { await saver.add([QueueItem(track)], to: playlist) }
        }
    }

    /// YouTube Music's suggestions, a handful at a time; a playlist it has none for gets the playing song's radio.
    private func suggest(from token: String?) async {
        if let token, let page = try? await ytm.playlistSuggestions(token), !page.tracks.isEmpty {
            suggested = page.tracks
            refresh = page.refresh
            seed = nil
        } else if let playing = player.current, let radio = try? await ytm.radio(videoID: playing.videoID) {
            suggested = Array(radio.tracks.prefix(8))
            refresh = nil
            seed = playing.title
        }
    }

    /// Songs only, a moment after the typing stops.
    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return results = [] }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled, let found = try? await ytm.search(text, filter: .songs) else { return }
        results = Array(found.sections.flatMap(\.items).compactMap(\.track).prefix(10))
    }
}
