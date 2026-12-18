import SwiftUI
import YTMKit

/// Interactive Up Next queue panel inside Now Playing with drag-to-reorder, swipe-to-remove,
/// Autoplay toggle, and Related tracks.
struct QueueSheetView: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(LyricsStore.self) private var lyrics
    @Environment(ThemeStore.self) private var theme

    var body: some View {
        @Bindable var player = player

        List {
            Section {
                Toggle(isOn: $player.autoplayEnabled) {
                    Label("Autoplay Similar Songs", systemImage: "infinity")
                        .foregroundStyle(.white)
                }
                .tint(theme.accent)
                .listRowBackground(Color.white.opacity(0.08))
            }

            Section {
                let upcoming = player.upcomingItems
                if upcoming.isEmpty {
                    Text("Queue is empty")
                        .foregroundStyle(.white.opacity(0.6))
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(upcoming) { item in
                        Button {
                            player.jump(to: item)
                        } label: {
                            HStack(spacing: 12) {
                                ArtworkView(url: item.smallArtworkURL ?? item.artworkURL, cornerRadius: 6)
                                    .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text(item.artist)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.68))
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                    }
                    .onMove { from, to in
                        player.moveUpcoming(from: from, to: to)
                    }
                    .onDelete { offsets in
                        player.removeUpcoming(at: offsets)
                    }
                }
            } header: {
                HStack {
                    Text("Up Next")
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    if !player.upcomingItems.isEmpty {
                        Button("Clear") {
                            player.clearUpcoming()
                        }
                        .font(.caption)
                        .foregroundStyle(theme.accent)
                    }
                }
            }

            if !lyrics.relatedTracks.isEmpty {
                Section {
                    ForEach(lyrics.relatedTracks) { track in
                        HStack(spacing: 12) {
                            Button {
                                player.play(track)
                            } label: {
                                HStack(spacing: 12) {
                                    ArtworkView(url: track.thumbnails.first?.url, cornerRadius: 6)
                                        .frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(track.artists.map(\.name).joined(separator: ", "))
                                            .font(.caption)
                                            .foregroundStyle(.white.opacity(0.68))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                player.addToQueue(track)
                            } label: {
                                Image(systemName: "plus.circle")
                                    .foregroundStyle(.white.opacity(0.75))
                                    .frame(width: 34, height: 34)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Add to Queue")
                        }
                        .listRowBackground(Color.clear)
                    }
                } header: {
                    Text("Similar Songs")
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(.active))
    }
}
