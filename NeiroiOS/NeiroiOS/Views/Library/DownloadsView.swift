import SwiftUI
import YTMKit

/// Offline downloaded tracks library with Play/Shuffle, live download progress, search filter,
/// and storage management. Available even when offline or signed out.
struct DownloadsView: View {
    @Environment(DownloadStore.self) private var downloads
    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme

    @State private var searchQuery = ""
    @State private var showClearConfirm = false

    private var filteredDownloads: [DownloadedTrack] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return downloads.downloads }
        return downloads.downloads.filter {
            $0.item.title.localizedCaseInsensitiveContains(q)
                || $0.item.artist.localizedCaseInsensitiveContains(q)
                || ($0.item.album?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    var body: some View {
        Group {
            if downloads.downloads.isEmpty && downloads.activeProgress.isEmpty {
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
                                HStack(spacing: 12) {
                                    ProgressView(value: progress)
                                        .tint(theme.accent)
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
                                    player.play(filteredDownloads.map(\.item).shuffled(), startingAt: 0)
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
