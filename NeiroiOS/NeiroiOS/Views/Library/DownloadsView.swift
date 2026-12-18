import SwiftUI
import YTMKit

/// Offline downloaded tracks library with Play/Shuffle, live download progress, search filter,
/// and storage management. Available even when offline or signed out.
struct DownloadsView: View {
    private enum SortOption: String, CaseIterable {
        case recent
        case title
        case artist
        case size

        var label: String {
            switch self {
            case .recent: String(localized: "Recently Downloaded")
            case .title: String(localized: "Title")
            case .artist: String(localized: "Artist")
            case .size: String(localized: "File Size")
            }
        }
    }

    @Environment(DownloadStore.self) private var downloads
    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme

    @State private var searchQuery = ""
    @State private var sortOption: SortOption = .recent
    @State private var showClearConfirm = false

    private var filteredDownloads: [DownloadedTrack] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let base: [DownloadedTrack]
        if q.isEmpty {
            base = downloads.downloads
        } else {
            base = downloads.downloads.filter {
                $0.item.title.localizedCaseInsensitiveContains(q)
                    || $0.item.artist.localizedCaseInsensitiveContains(q)
                    || ($0.item.album?.localizedCaseInsensitiveContains(q) ?? false)
            }
        }
        switch sortOption {
        case .recent:
            return base
        case .title:
            return base.sorted { $0.item.title.localizedCaseInsensitiveCompare($1.item.title) == .orderedAscending }
        case .artist:
            return base.sorted {
                let cmp = $0.item.artist.localizedCaseInsensitiveCompare($1.item.artist)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return $0.item.title.localizedCaseInsensitiveCompare($1.item.title) == .orderedAscending
            }
        case .size:
            return base.sorted { $0.fileSize > $1.fileSize }
        }
    }

    var body: some View {
        Group {
            if downloads.downloads.isEmpty && downloads.activeProgress.isEmpty && downloads.failedMessages.isEmpty {
                ContentUnavailableView(
                    "No Downloaded Songs",
                    systemImage: "arrow.down.circle",
                    description: Text("Download songs or albums from the menu to listen offline anytime.")
                )
            } else {
                List {
                    if !downloads.activeProgress.isEmpty {
                        Section("Downloading") {
                            ForEach(Array(downloads.activeProgress.keys.sorted()), id: \.self) { videoID in
                                let progress = downloads.activeProgress[videoID] ?? 0
                                let activeItem = downloads.activeItems[videoID]
                                HStack(spacing: 12) {
                                    ArtworkView(url: activeItem?.smallArtworkURL ?? activeItem?.artworkURL, cornerRadius: 6)
                                        .frame(width: 40, height: 40)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(activeItem?.title ?? videoID)
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(1)
                                        if let artist = activeItem?.artist, !artist.isEmpty {
                                            Text(artist)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        ProgressView(value: progress)
                                            .tint(theme.accent)
                                    }
                                    Text("\(Int((progress * 100).rounded()))%")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 36, alignment: .trailing)
                                    Button {
                                        downloads.cancelDownload(videoID)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Cancel")
                                }
                            }
                        }
                    }

                    if !downloads.failedMessages.isEmpty {
                        Section("Failed Downloads") {
                            ForEach(Array(downloads.failedMessages.keys.sorted()), id: \.self) { videoID in
                                let message = downloads.failedMessages[videoID] ?? ""
                                let failedItem = downloads.failedItems[videoID]
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(failedItem?.title ?? videoID)
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(1)
                                        Text(message)
                                            .font(.caption)
                                            .foregroundStyle(.red)
                                            .lineLimit(2)
                                    }
                                    Spacer(minLength: 8)
                                    if failedItem != nil {
                                        Button("Retry") {
                                            downloads.retryDownload(videoID)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                    Button {
                                        downloads.dismissFailed(videoID)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Dismiss")
                                }
                            }
                        }
                    }

                    if !filteredDownloads.isEmpty {
                        Section {
                            HStack(spacing: 12) {
                                Button {
                                    player.play(filteredDownloads.map(\.item), startingAt: 0)
                                } label: {
                                    Label("Play", systemImage: "play.fill")
                                        .fontWeight(.semibold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.borderedProminent)

                                Button {
                                    player.playShuffled(filteredDownloads.map(\.item))
                                } label: {
                                    Label("Shuffle", systemImage: "shuffle")
                                        .fontWeight(.semibold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.bordered)
                            }
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        }

                        Section {
                            ForEach(Array(filteredDownloads.enumerated()), id: \.element.id) { idx, record in
                                let isCurrent = player.current?.videoID == record.item.videoID
                                Button {
                                    player.play(filteredDownloads.map(\.item), startingAt: idx)
                                } label: {
                                    HStack(spacing: 12) {
                                        ZStack {
                                            ArtworkView(url: record.item.smallArtworkURL ?? record.item.artworkURL, cornerRadius: 6)
                                                .frame(width: 48, height: 48)
                                            if isCurrent {
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .fill(.black.opacity(0.48))
                                                    .frame(width: 48, height: 48)
                                                EqualizerBars(isPlaying: player.isPlaying)
                                            }
                                        }
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(record.item.title)
                                                .font(.body.weight(isCurrent ? .semibold : .regular))
                                                .foregroundStyle(isCurrent ? theme.accent : .primary)
                                                .lineLimit(1)
                                            HStack(spacing: 6) {
                                                Text(record.item.artist)
                                                    .lineLimit(1)
                                                Text("·")
                                                Text(ByteCountFormatter.string(fromByteCount: record.fileSize, countStyle: .file))
                                            }
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if let duration = record.duration ?? record.item.duration, duration > 0 {
                                            Text(NeiroTheme.formatTime(duration))
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        downloads.removeDownload(record.id)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        } header: {
                            HStack {
                                Text("\(filteredDownloads.count) Songs")
                                Spacer()
                                Text(downloads.formattedTotalSize)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .contentMargins(.bottom, player.current != nil ? 80 : 0, for: .scrollContent)
            }
        }
        .navigationTitle("Downloads")
        .toolbarVisibility(.visible, for: .navigationBar)
        .searchable(text: $searchQuery, prompt: "Filter downloads")
        .toolbar {
            if !downloads.downloads.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(SortOption.allCases, id: \.self) { option in
                            Button {
                                sortOption = option
                            } label: {
                                if sortOption == option {
                                    Label(option.label, systemImage: "checkmark")
                                } else {
                                    Text(option.label)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
        .confirmationDialog("Remove All Downloads?", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("Remove All (\(downloads.formattedTotalSize))", role: .destructive) {
                downloads.removeAllDownloads()
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
