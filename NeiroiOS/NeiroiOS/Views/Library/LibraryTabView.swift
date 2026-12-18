import SwiftUI
import YTMKit

struct LibraryTabView: View {
    let ytm: YTMClient
    let onNavigate: (NavigationRoute) -> Void

    @Environment(AccountStore.self) private var account
    @Environment(DownloadStore.self) private var downloads
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(PlayerEngine.self) private var player

    @State private var playlists: [PlaylistCard] = []
    @State private var isLoading = false
    @State private var playlistsError: String?
    @State private var actionError: String?
    @State private var showCreatePlaylist = false
    @State private var newPlaylistTitle = ""

    var body: some View {
        Group {
            if !account.isSignedIn {
                List {
                    Section {
                        downloadsRow
                    }

                    Section {
                        ContentUnavailableView {
                            Label("Your Music Library", systemImage: "music.note.list")
                        } description: {
                            Text("Sign in with your Google account to access Liked Songs, playlists, saved albums, and listening history.")
                        } actions: {
                            Button("Sign In") {
                                coordinator.showSignIn = true
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.insetGrouped)
                .contentMargins(.bottom, player.current != nil ? 80 : 0, for: .scrollContent)
            } else {
                List {
                    Section {
                        downloadsRow

                        Button {
                            onNavigate(.likedSongs)
                        } label: {
                            Label("Liked Songs", systemImage: "hand.thumbsup.fill")
                                .foregroundStyle(.primary)
                        }

                        Button {
                            onNavigate(.history)
                        } label: {
                            Label("History", systemImage: "clock.fill")
                                .foregroundStyle(.primary)
                        }

                        Button {
                            onNavigate(.librarySection(.playlists, title: String(localized: "Playlists")))
                        } label: {
                            Label("Playlists", systemImage: "music.note.list")
                                .foregroundStyle(.primary)
                        }

                        Button {
                            onNavigate(.librarySection(.albums, title: String(localized: "Albums")))
                        } label: {
                            Label("Albums", systemImage: "square.stack.fill")
                                .foregroundStyle(.primary)
                        }

                        Button {
                            onNavigate(.librarySection(.artists, title: String(localized: "Artists")))
                        } label: {
                            Label("Artists", systemImage: "person.2.fill")
                                .foregroundStyle(.primary)
                        }
                    }

                    Section("Playlists") {
                        if isLoading && playlists.isEmpty {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                        } else if let playlistsError, playlists.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(playlistsError)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Button("Retry") {
                                    Task { await loadPlaylists() }
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.vertical, 4)
                        } else {
                            ForEach(playlists.filter { $0.browseID != "VLLM" }, id: \.browseID) { playlist in
                                Button {
                                    onNavigate(.collection(browseID: playlist.browseID, title: playlist.title))
                                } label: {
                                    HStack(spacing: 12) {
                                        ArtworkView(url: playlist.thumbnails.last?.url, cornerRadius: 6)
                                            .frame(width: 48, height: 48)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(playlist.title)
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if !playlist.subtitle.isEmpty {
                                                Text(playlist.subtitle)
                                                    .font(.subheadline)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .contentMargins(.bottom, player.current != nil ? 80 : 0, for: .scrollContent)
                .refreshable {
                    await loadPlaylists()
                }
            }
        }
        .navigationTitle("Library")
        .toolbar {
            if account.isSignedIn {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showCreatePlaylist = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New Playlist")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    coordinator.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Settings")
            }
        }
        .alert("New Playlist", isPresented: $showCreatePlaylist) {
            TextField("Title", text: $newPlaylistTitle)
            Button("Cancel", role: .cancel) { newPlaylistTitle = "" }
            Button("Create") {
                let title = newPlaylistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                newPlaylistTitle = ""
                guard !title.isEmpty else { return }
                Task {
                    do {
                        _ = try await account.createPlaylist(title: title, privacy: .private)
                        await loadPlaylists()
                    } catch {
                        actionError = error.localizedDescription
                    }
                }
            }
        }
        .alert("Couldn't Load", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            if let actionError {
                Text(actionError)
            }
        }
        .task(id: account.sessionVersion) {
            if account.isSignedIn {
                await loadPlaylists()
            } else {
                playlists = []
                playlistsError = nil
            }
        }
    }

    private var downloadsRow: some View {
        Button {
            onNavigate(.downloads)
        } label: {
            HStack {
                Label("Downloads", systemImage: "arrow.down.circle.fill")
                    .foregroundStyle(.primary)
                Spacer()
                if !downloads.activeProgress.isEmpty {
                    ProgressView()
                        .controlSize(.mini)
                }
                if !downloads.downloads.isEmpty {
                    Text("\(downloads.downloads.count) · \(downloads.formattedTotalSize)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
    }

    private func loadPlaylists() async {
        isLoading = true
        playlistsError = nil
        do {
            let fetched = try await ytm.playlists()
            guard !Task.isCancelled else { return }
            playlists = fetched
        } catch {
            guard !Task.isCancelled else { return }
            playlistsError = error.localizedDescription
        }
        isLoading = false
    }
}
