import SwiftUI
import YTMKit

/// Edit sheet for user-owned YouTube Music playlists: rename, edit description, change privacy,
/// drag-reorder tracks (synced via `YTMClient.movePlaylistEntries`), and delete playlist.
struct PlaylistEditSheet: View {
    let browseID: String
    let ytm: YTMClient
    let initialTitle: String
    let initialDescription: String
    let initialTracks: [Track]
    let onSaved: (_ title: String, _ description: String, _ tracks: [Track]) -> Void
    let onDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var descriptionText: String
    @State private var privacy: PlaylistPrivacy = .private
    @State private var changePrivacy = false
    @State private var tracks: [Track]
    @State private var isSaving = false
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?

    init(
        browseID: String,
        ytm: YTMClient,
        initialTitle: String,
        initialDescription: String,
        initialTracks: [Track],
        onSaved: @escaping (_ title: String, _ description: String, _ tracks: [Track]) -> Void,
        onDeleted: @escaping () -> Void
    ) {
        self.browseID = browseID
        self.ytm = ytm
        self.initialTitle = initialTitle
        self.initialDescription = initialDescription
        self.initialTracks = initialTracks
        self.onSaved = onSaved
        self.onDeleted = onDeleted
        _title = State(initialValue: initialTitle)
        _descriptionText = State(initialValue: initialDescription)
        _tracks = State(initialValue: initialTracks)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Playlist Info") {
                    TextField("Title", text: $title)
                    TextField("Description", text: $descriptionText, axis: .vertical)
                        .lineLimit(2...4)

                    Toggle("Update Privacy", isOn: $changePrivacy)
                    if changePrivacy {
                        Picker("Privacy", selection: $privacy) {
                            Text("Private").tag(PlaylistPrivacy.private)
                            Text("Unlisted").tag(PlaylistPrivacy.unlisted)
                            Text("Public").tag(PlaylistPrivacy.public)
                        }
                    }
                }

                if !tracks.isEmpty {
                    Section("Track Order (Drag to Reorder)") {
                        ForEach(Array(tracks.enumerated()), id: \.offset) { _, track in
                            HStack(spacing: 10) {
                                ArtworkView(url: track.thumbnails.first?.url, cornerRadius: 6, pixelSize: 160)
                                    .frame(width: 40, height: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Text(track.artists.map(\.name).joined(separator: ", "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .onMove { from, to in
                            tracks.move(fromOffsets: from, toOffset: to)
                        }
                        .onDelete { offsets in
                            tracks.remove(atOffsets: offsets)
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button("Delete Playlist", role: .destructive) {
                        showDeleteConfirm = true
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await saveChanges() }
                    }
                    .disabled(isSaving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("Delete this playlist?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Delete Playlist", role: .destructive) {
                    Task { await deleteNow() }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func saveChanges() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDesc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            // 1. Metadata edits
            let titleChanged = trimmedTitle != initialTitle
            let descChanged = trimmedDesc != initialDescription
            if titleChanged || descChanged || changePrivacy {
                try await ytm.editPlaylist(
                    browseID,
                    title: titleChanged ? trimmedTitle : nil,
                    description: descChanged ? trimmedDesc : nil,
                    privacy: changePrivacy ? privacy : nil
                )
            }

            // 2. Removals
            let remainingSetIDs = Set(tracks.compactMap(\.setVideoID))
            let removed = initialTracks.filter { track in
                guard let sid = track.setVideoID else { return false }
                return !remainingSetIDs.contains(sid)
            }
            if !removed.isEmpty {
                try await ytm.removePlaylistEntries(browseID, removed)
            }

            // 3. Reordering via minimal move sequence
            let survivingOld = initialTracks.compactMap(\.setVideoID).filter { remainingSetIDs.contains($0) }
            let newOrder = tracks.compactMap(\.setVideoID)
            if survivingOld.count == newOrder.count && survivingOld != newOrder {
                let moves = YTMClient.moves(from: survivingOld, to: newOrder)
                if !moves.isEmpty {
                    try await ytm.movePlaylistEntries(browseID, moves)
                }
            }

            onSaved(trimmedTitle, trimmedDesc, tracks)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteNow() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await ytm.deletePlaylist(browseID)
            onDeleted()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
