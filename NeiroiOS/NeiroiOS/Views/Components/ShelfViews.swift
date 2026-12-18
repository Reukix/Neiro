import SwiftUI
import YTMKit

/// Renders a `YTMKit.Shelf` using iPhone-native layouts: full-width feature cards for Explore's top
/// destinations (New Releases / Charts / Moods & Genres), 2-column grids for category buttons, ranked
/// full-width rows on detail pages, and responsive carousels on Home/Explore feeds.
struct ShelfSectionView: View {
    let shelf: Shelf
    var isDetailPage = false
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isWide: Bool { horizontalSizeClass == .regular }
    private var horizontalPadding: CGFloat { DuoLayout.horizontalMargin(isWide: isWide) }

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
                .padding(.horizontal, horizontalPadding)
            }

            if isAllButtons {
                if isExploreHeroButtons {
                    exploreHeroButtonsRow
                } else {
                    moodButtonsGrid
                }
            } else if isAllTracks {
                if isDetailPage {
                    fullWidthTrackList
                } else {
                    quickPicksList
                }
            } else if isDetailPage && isAllCards && shelf.items.count >= 4 {
                adaptiveCardGrid
            } else {
                cardCarousel
            }
        }
    }

    private var buttons: [BrowseButton] {
        shelf.items.compactMap { if case .button(let b) = $0 { b } else { nil } }
    }

    private var tracks: [Track] {
        shelf.items.compactMap { if case .track(let t) = $0 { t } else { nil } }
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

    private var isAllCards: Bool {
        !shelf.items.isEmpty && shelf.items.allSatisfy {
            switch $0 {
            case .album, .playlist, .artist: true
            case .track, .button: false
            }
        }
    }

    /// Explore's top 3 shortcut destinations (New releases, Charts, Moods & genres).
    private var isExploreHeroButtons: Bool {
        buttons.count <= 4 && (shelf.title?.isEmpty ?? true || buttons.contains { $0.icon != nil })
    }

    private var exploreHeroButtonsRow: some View {
        HStack(spacing: isWide ? 14 : 10) {
            ForEach(Array(buttons.enumerated()), id: \.offset) { idx, button in
                let tint = heroButtonTint(for: button, index: idx)
                Button {
                    onNavigate(.browse(browseID: button.browseID, params: button.params, title: button.title))
                } label: {
                    Group {
                        if isWide {
                            HStack(spacing: 12) {
                                Image(systemName: heroIconName(for: button, index: idx))
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(tint)
                                    .frame(width: 40, height: 40)
                                    .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                                Text(button.title)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)

                                Spacer(minLength: 4)

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 12) {
                                Image(systemName: heroIconName(for: button, index: idx))
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(tint)
                                    .frame(width: 34, height: 34)
                                    .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                                Text(button.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(isWide ? 14 : 12)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [tint.opacity(0.14), Color.secondary.opacity(0.08)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(tint.opacity(0.22), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, horizontalPadding)
    }

    private var moodButtonsGrid: some View {
        let previewLimit = isWide ? 12 : 8
        let visible = (!isDetailPage && shelf.seeAll != nil && buttons.count > previewLimit)
            ? Array(buttons.prefix(previewLimit))
            : buttons
        let columns = [
            GridItem(.adaptive(minimum: isWide ? 190 : 156), spacing: 10),
        ]
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(Array(visible.enumerated()), id: \.offset) { _, button in
                let color = accentColor(for: button.color)
                Button {
                    onNavigate(.browse(browseID: button.browseID, params: button.params, title: button.title))
                } label: {
                    HStack(spacing: 10) {
                        Capsule()
                            .fill(color)
                            .frame(width: 4.5, height: 26)
                        Text(button.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(color.opacity(0.08))
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.secondary.opacity(0.08))
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, horizontalPadding)
    }

    private var fullWidthTrackList: some View {
        LazyVStack(spacing: 10) {
            ForEach(Array(tracks.enumerated()), id: \.offset) { idx, track in
                TrackRowView(
                    track: track,
                    onPlay: { player.play(tracks, startingAt: idx) },
                    onNavigate: onNavigate
                )
                .padding(.horizontal, horizontalPadding)
            }
        }
    }

    private var quickPicksList: some View {
        let columns = stride(from: 0, to: tracks.count, by: 4).map {
            Array(tracks[$0..<min($0 + 4, tracks.count)])
        }
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: isWide ? 20 : 16) {
                ForEach(Array(columns.enumerated()), id: \.offset) { colIndex, columnTracks in
                    VStack(spacing: 10) {
                        ForEach(Array(columnTracks.enumerated()), id: \.offset) { rowIndex, track in
                            let flatIndex = colIndex * 4 + rowIndex
                            TrackRowView(
                                track: track,
                                onPlay: { player.play(tracks, startingAt: flatIndex) },
                                onNavigate: onNavigate
                            )
                        }
                    }
                    .frame(width: isWide ? 352 : 316)
                }
            }
            .duoHorizontalCarouselPadding(base: horizontalPadding)
        }
        .scrollTargetBehavior(.viewAligned)
    }

    private var adaptiveCardGrid: some View {
        let columns = [
            GridItem(.adaptive(minimum: isWide ? 168 : 150), spacing: 16),
        ]
        return LazyVGrid(columns: columns, spacing: 18) {
            ForEach(Array(shelf.items.enumerated()), id: \.offset) { _, item in
                ShelfCardView(item: item, fluidWidth: true, onNavigate: onNavigate)
            }
        }
        .padding(.horizontal, horizontalPadding)
    }

    private var cardCarousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: isWide ? 16 : 14) {
                ForEach(Array(shelf.items.enumerated()), id: \.offset) { _, item in
                    ShelfCardView(item: item, cardWidth: isWide ? 168 : 148, onNavigate: onNavigate)
                }
            }
            .duoHorizontalCarouselPadding(base: horizontalPadding)
        }
    }

    private func accentColor(for argb: UInt32?) -> Color {
        guard let argb else { return theme.accent }
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    private func heroIconName(for button: BrowseButton, index: Int) -> String {
        switch button.icon {
        case "MUSIC_NEW_RELEASE": return "sparkles"
        case "TRENDING_UP": return "chart.line.uptrend.xyaxis"
        case "MOOD": return "face.smiling"
        case "PODCASTS": return "mic.fill"
        default:
            let fallback = ["sparkles", "chart.line.uptrend.xyaxis", "face.smiling", "music.note.list"]
            return fallback[index % fallback.count]
        }
    }

    private func heroButtonTint(for button: BrowseButton, index: Int) -> Color {
        switch button.icon {
        case "MUSIC_NEW_RELEASE": return theme.accent
        case "TRENDING_UP": return Color(red: 0.16, green: 0.56, blue: 1.0)
        case "MOOD": return Color(red: 0.72, green: 0.36, blue: 0.96)
        default:
            let palette: [Color] = [theme.accent, Color(red: 0.16, green: 0.56, blue: 1.0), Color(red: 0.72, green: 0.36, blue: 0.96)]
            return palette[index % palette.count]
        }
    }
}

struct ShelfCardView: View {
    let item: ShelfItem
    var fluidWidth = false
    var cardWidth: CGFloat = 148
    let onNavigate: (NavigationRoute) -> Void

    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme

    var body: some View {
        switch item {
        case .album(let album):
            cardButton(
                url: album.thumbnails.last?.url ?? album.thumbnails.first?.url,
                title: album.title,
                subtitle: album.subtitle,
                isCircular: false
            ) {
                onNavigate(.collection(browseID: album.browseID, title: album.title))
            }
        case .playlist(let playlist):
            cardButton(
                url: playlist.thumbnails.last?.url ?? playlist.thumbnails.first?.url,
                title: playlist.title,
                subtitle: playlist.subtitle,
                isCircular: false
            ) {
                onNavigate(.collection(browseID: playlist.browseID, title: playlist.title))
            }
        case .artist(let artist):
            cardButton(
                url: artist.thumbnails.last?.url ?? artist.thumbnails.first?.url,
                title: artist.name,
                subtitle: artist.subtitle,
                isCircular: true
            ) {
                onNavigate(.artist(browseID: artist.browseID, name: artist.name))
            }
        case .track(let track):
            cardButton(
                url: track.thumbnails.last?.url ?? track.thumbnails.first?.url,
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
                .frame(maxWidth: fluidWidth ? .infinity : cardWidth)
                .aspectRatio(1, contentMode: .fit)
                .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func cardButton(url: URL?, title: String, subtitle: String, isCircular: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: isCircular ? .center : .leading, spacing: 6) {
                if fluidWidth {
                    ArtworkView(url: url, cornerRadius: 10, isCircular: isCircular, pixelSize: 544)
                        .aspectRatio(1, contentMode: .fit)
                } else {
                    ArtworkView(url: url, cornerRadius: 10, isCircular: isCircular, pixelSize: 544)
                        .frame(width: cardWidth, height: cardWidth)
                }
                VStack(alignment: isCircular ? .center : .leading, spacing: 2) {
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
                .frame(minHeight: 52, alignment: .top)
            }
            .frame(maxWidth: fluidWidth ? .infinity : cardWidth, alignment: isCircular ? .center : .leading)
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
