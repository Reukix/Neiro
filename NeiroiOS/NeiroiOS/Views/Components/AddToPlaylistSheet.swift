import SwiftUI
import YTMKit

/// Sheet for adding/removing a song across the signed-in account's playlists or creating a new playlist.
struct AddToPlaylistSheet: View {
    let track: Track
    let ytm: YTMClient

    @Environment(AccountStore.self) private var account
    @Environment(ThemeStore.self) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var holding: Set<String> = []
    @State private var isLoading = true
    @State private var busyPlaylistID: String?
    @State private var showCreateForm = false
    @State private var newTitle = ""
    @State private var newPrivacy: PlaylistPrivacy = .private
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showCreateForm.toggle()
                    } label: {
                        Label("New Playlist", systemImage: "plus.circle.fill")
                            .fontWeight(.medium)
                    }

                    if showCreateForm {
                        TextField("Playlist Title", text: $newTitle)
                        Picker("Privacy", selection: $newPrivacy) {
                            Text("Private").tag(PlaylistPrivacy.private)
                            Text("Unlisted").tag(PlaylistPrivacy.unlisted)
                            Text("Public").tag(PlaylistPrivacy.public)
                        }
                        Button("Create & Add Song") {
                            Task { await createAndAdd() }
                        }
                        .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section("Your Playlists") {
                    if isLoading {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    } else if account.editablePlaylists.isEmpty {
                        Text("No editable playlists found.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(account.editablePlaylists, id: \.browseID) { playlist in
                            let bareID = String(playlist.browseID.trimmingPrefix("VL"))
                            let isIncluded = holding.contains(bareID)
                            Button {
                                Task { await toggle(playlistID: bareID, currentlyIncluded: isIncluded) }
                            } label: {
                                HStack(spacing: 12) {
                                    ArtworkView(url: playlist.thumbnails.first?.url, cornerRadius: 6)
                                        .frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(playlist.title)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if !playlist.subtitle.isEmpty {
                                            Text(playlist.subtitle)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if busyPlaylistID == bareID {
                                        ProgressView()
                                    } else {
                                        Image(systemName: isIncluded ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(isIncluded ? theme.accent : .secondary)
                                    }
                                }
                            }
                            .disabled(busyPlaylistID != nil)
                        }
                    }
                }
            }
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: track.videoID) {
                isLoading = true
                errorMessage = nil
                holding = []
                if account.editablePlaylists.isEmpty {
                    await account.refreshLibraryMetadata()
                }
                guard !Task.isCancelled else { return }
                holding = (try? await ytm.playlists(holding: track.videoID)) ?? []
                guard !Task.isCancelled else { return }
                isLoading = false
            }
        }
    }

    private func toggle(playlistID: String, currentlyIncluded: Bool) async {
        busyPlaylistID = playlistID
        errorMessage = nil
        defer { busyPlaylistID = nil }
        do {
            if currentlyIncluded {
                try await ytm.removeFromPlaylist(playlistID, videoID: track.videoID)
                holding.remove(playlistID)
            } else {
                _ = try await ytm.addToPlaylist(playlistID, videoID: track.videoID)
                holding.insert(playlistID)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createAndAdd() async {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        errorMessage = nil
        do {
            let createdID = try await account.createPlaylist(
                title: trimmed,
                privacy: newPrivacy,
                videoIDs: [track.videoID]
            )
            holding.insert(createdID)
            newTitle = ""
            showCreateForm = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
