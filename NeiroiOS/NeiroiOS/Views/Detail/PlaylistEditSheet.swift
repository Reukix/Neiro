import SwiftUI
import YTMKit

/// Edit sheet for user-owned YouTube Music playlists: rename, edit description, change privacy,
/// drag-reorder tracks (synced via `YTMClient.movePlaylistEntries`), and delete playlist.
struct PlaylistEditSheet: View {
    private struct EditableTrack: Identifiable, Hashable {
        let id: String
        let track: Track
    }

    let browseID: String
    let ytm: YTMClient
    let initialTitle: String
    let initialDescription: String
    let initialPrivacy: PlaylistPrivacy?
    let initialTracks: [Track]
    let sorts: [PlaylistSort]
    let onSaved: (_ title: String, _ description: String, _ tracks: [Track]) -> Void
    let onDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var descriptionText: String
    @State private var privacy: PlaylistPrivacy
    @State private var changePrivacy = false
    @State private var editableTracks: [EditableTrack]
    @State private var isSaving = false
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?

    init(
        browseID: String,
        ytm: YTMClient,
        initialTitle: String,
        initialDescription: String,
        initialPrivacy: PlaylistPrivacy? = nil,
        initialTracks: [Track],
        sorts: [PlaylistSort] = [],
        onSaved: @escaping (_ title: String, _ description: String, _ tracks: [Track]) -> Void,
        onDeleted: @escaping () -> Void
    ) {
        self.browseID = browseID
        self.ytm = ytm
        self.initialTitle = initialTitle
        self.initialDescription = initialDescription
        self.initialPrivacy = initialPrivacy
        self.initialTracks = initialTracks
        self.sorts = sorts
        self.onSaved = onSaved
        self.onDeleted = onDeleted
        _title = State(initialValue: initialTitle)
        _descriptionText = State(initialValue: initialDescription)
        _privacy = State(initialValue: initialPrivacy ?? .private)
        var seenIDs = Set<String>()
        _editableTracks = State(initialValue: initialTracks.enumerated().map { idx, track in
            let base = track.setVideoID ?? track.videoID
            let uniqueID = seenIDs.insert(base).inserted ? base : "\(base)#\(idx)"
            return EditableTrack(id: uniqueID, track: track)
        })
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

                if !editableTracks.isEmpty {
                    Section("Track Order (Drag to Reorder)") {
                        ForEach(editableTracks) { entry in
                            let track = entry.track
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
                            editableTracks.move(fromOffsets: from, toOffset: to)
                        }
                        .onDelete { offsets in
                            editableTracks.remove(atOffsets: offsets)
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

            let finalTracks = editableTracks.map(\.track)

            // 2. Removals
            let remainingSetIDs = Set(finalTracks.compactMap(\.setVideoID))
            let remainingVideoIDs = Set(finalTracks.map(\.videoID))
            let removed = initialTracks.filter { track in
                if let sid = track.setVideoID {
                    return !remainingSetIDs.contains(sid)
                }
                return !remainingVideoIDs.contains(track.videoID)
            }
            if !removed.isEmpty {
                try await ytm.removePlaylistEntries(browseID, removed)
            }

            // 3. Reordering via minimal move sequence
            let survivingOld = initialTracks.compactMap(\.setVideoID).filter { remainingSetIDs.contains($0) }
            let newOrder = finalTracks.compactMap(\.setVideoID)
            if survivingOld.count == newOrder.count && survivingOld != newOrder {
                // YouTube Music only accepts ACTION_MOVE_VIDEO_BEFORE when the playlist uses manual ordering.
                if let selectedSort = sorts.first(where: \.isSelected),
                   !selectedSort.isManual,
                   let manualSort = sorts.first(where: \.isManual) {
                    try await ytm.sortPlaylist(manualSort)
                }
                let moves = YTMClient.moves(from: survivingOld, to: newOrder)
                if !moves.isEmpty {
                    try await ytm.movePlaylistEntries(browseID, moves)
                }
            }

            onSaved(trimmedTitle, trimmedDesc, finalTracks)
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
