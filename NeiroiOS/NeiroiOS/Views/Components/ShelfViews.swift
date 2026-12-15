import SwiftUI
import YTMKit

/// Renders a `YTMKit.Shelf` using native iOS layout patterns: horizontal card carousels for albums/
/// playlists/artists, paged 4-row quick-picks grids for song shelves, and colored pills for mood buttons.
struct ShelfSectionView: View {
    let shelf: Shelf
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title = shelf.title, !title.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.title3.bold())
                        .lineLimit(1)
                    Spacer()
                    if let seeAll = shelf.seeAll {
                        Button("See All") {
                            if seeAll.browseID.hasPrefix("VL") || seeAll.browseID.hasPrefix("MPRE") {
                                onNavigate(.collection(browseID: seeAll.browseID, title: title))
                            } else {
                                onNavigate(.browse(browseID: seeAll.browseID, params: seeAll.params, title: title))
                            }
                        }
                        .font(.subheadline.weight(.medium))
                    }
                }
                .padding(.horizontal, 16)
            }

            if isAllButtons {
                moodButtonsCarousel
            } else if isAllTracks {
                quickPicksList
            } else {
                cardCarousel
            }
        }
    }

    private var isAllTracks: Bool {
        !shelf.items.isEmpty && shelf.items.allSatisfy {
            if case .track = $0 { true } else { false }
        }
    }

    private var isAllButtons: Bool {
        !shelf.items.isEmpty && shelf.items.allSatisfy {
            if case .button = $0 { true } else { false }
        }
    }

    private var tracks: [Track] {
        shelf.items.compactMap { if case .track(let t) = $0 { t } else { nil } }
    }

    private var quickPicksList: some View {
        let columns = stride(from: 0, to: tracks.count, by: 4).map {
            Array(tracks[$0..<min($0 + 4, tracks.count)])
        }
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(Array(columns.enumerated()), id: \.offset) { colIndex, columnTracks in
                    VStack(spacing: 10) {
                        ForEach(Array(columnTracks.enumerated()), id: \.element.videoID) { rowIndex, track in
                            let flatIndex = colIndex * 4 + rowIndex
                            TrackRowView(
                                track: track,
                                onPlay: { player.play(tracks, startingAt: flatIndex) },
                                onNavigate: onNavigate
                            )
                        }
                    }
                    .frame(width: 310)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollTargetBehavior(.viewAligned)
    }

    private var moodButtonsCarousel: some View {
        let buttons = shelf.items.compactMap { if case .button(let b) = $0 { b } else { nil } }
        let rows = [GridItem(.fixed(44), spacing: 10), GridItem(.fixed(44), spacing: 10), GridItem(.fixed(44), spacing: 10)]
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHGrid(rows: rows, spacing: 10) {
                ForEach(Array(buttons.enumerated()), id: \.offset) { _, button in
                    Button {
                        onNavigate(.browse(browseID: button.browseID, params: button.params, title: button.title))
                    } label: {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(accentColor(for: button.color))
                                .frame(width: 4, height: 22)
                            Text(button.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                        }
                        .padding(.horizontal, 10)
                        .frame(width: 156, height: 44)
                        .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var cardCarousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(Array(shelf.items.enumerated()), id: \.offset) { _, item in
                    ShelfCardView(item: item, onNavigate: onNavigate)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func accentColor(for argb: UInt32?) -> Color {
        guard let argb else { return theme.accent }
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

struct ShelfCardView: View {
    let item: ShelfItem
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme

    var body: some View {
        switch item {
        case .album(let album):
            cardButton(
                url: QueueItem.highResArtworkURL(from: album.thumbnails.last?.url),
                title: album.title,
                subtitle: album.subtitle,
                isCircular: false
            ) {
                onNavigate(.collection(browseID: album.browseID, title: album.title))
            }
        case .playlist(let playlist):
            cardButton(
                url: QueueItem.highResArtworkURL(from: playlist.thumbnails.last?.url),
                title: playlist.title,
                subtitle: playlist.subtitle,
                isCircular: false
            ) {
                onNavigate(.collection(browseID: playlist.browseID, title: playlist.title))
            }
        case .artist(let artist):
            cardButton(
                url: QueueItem.highResArtworkURL(from: artist.thumbnails.last?.url),
                title: artist.name,
                subtitle: artist.subtitle,
                isCircular: true
            ) {
                onNavigate(.artist(browseID: artist.browseID, name: artist.name))
            }
        case .track(let track):
            cardButton(
                url: QueueItem.highResArtworkURL(from: track.thumbnails.last?.url),
                title: track.title,
                subtitle: track.artists.map(\.name).joined(separator: ", "),
                isCircular: false
            ) {
                player.play(track)
            }
        case .button(let button):
            Button {
                onNavigate(.browse(browseID: button.browseID, params: button.params, title: button.title))
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: iconName(button.icon))
                        .font(.title2)
                        .foregroundStyle(theme.accent)
                    Text(button.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .frame(width: 148, height: 148)
                .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func cardButton(url: URL?, title: String, subtitle: String, isCircular: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: isCircular ? .center : .leading, spacing: 6) {
                ArtworkView(url: url, cornerRadius: 10, isCircular: isCircular)
                    .frame(width: 148, height: 148)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(isCircular ? .center : .leading)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: 148, alignment: isCircular ? .center : .leading)
        }
        .buttonStyle(.plain)
    }

    private func iconName(_ icon: String?) -> String {
        switch icon {
        case "TRENDING_UP": "chart.line.uptrend.xyaxis"
        case "MUSIC_NEW_RELEASE": "sparkles"
        case "MOOD": "face.smiling"
        default: "music.note.list"
        }
    }
}
