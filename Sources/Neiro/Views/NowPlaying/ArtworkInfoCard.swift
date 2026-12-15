import SwiftUI
import YTMKit

/// Tabs on the back of Now Playing's flippable artwork card.
enum ArtworkInfoTab: String, CaseIterable, Identifiable {
    case track, album, artist
    var id: Self { self }
    var title: LocalizedStringKey {
        switch self {
        case .track: "Track"
        case .album: "Album"
        case .artist: "Artist"
        }
    }
}

/// Now Playing's cover artwork that flips 180° in place to reveal Track copyright/credits,
/// Album details, and Artist details in a card respecting the system Light/Dark appearance.
struct FlippableArtwork: View {
    let art: URL?
    let cover: Namespace.ID
    let size: CGSize
    let extras: SongExtras
    let systemColorScheme: ColorScheme
    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flipped = false
    @State private var hovering = false

    var body: some View {
        ZStack {
            front
                .opacity(flipped ? 0 : 1)
                .allowsHitTesting(!flipped)
                .accessibilityHidden(flipped)
            ArtworkInfoSheet(extras: extras, systemColorScheme: systemColorScheme, isPresented: flipped) {
                flipped = false
            }
            .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (x: 0, y: 1, z: 0))
            .opacity(flipped ? 1 : 0)
            .allowsHitTesting(flipped)
            .accessibilityHidden(!flipped)
        }
        .rotation3DEffect(.degrees(reduceMotion ? 0 : (flipped ? 180 : 0)),
                          axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        // Before the frame, so the cover takes the size it's flying through.
        .matchedGeometryEffect(id: "cover", in: cover, properties: reduceMotion ? [] : .frame)
        .frame(width: size.width, height: size.height)
        .shadow(color: .black.opacity(0.5), radius: 30, y: 24)
        .scaleEffect(player.isPlaying || flipped ? 1 : 0.94)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.22), value: flipped)
        .animation(.spring(duration: 0.5, bounce: 0.3), value: player.isPlaying)
        .onHover { hovering = $0 }
        .onChange(of: player.current?.albumID) { _, _ in flipped = false }
    }

    private var front: some View {
        Color.clear   // bounds the filled picture, whatever size it flies through
            .overlay { ArtworkView(url: art, fallback: player.current?.artworkURL) }
            .clipShape(.rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
            .songDrag { player.current.map { [Track($0)] } ?? [] }   // onto a playlist
            .onTapGesture {
                if player.current != nil { flipped = true }
            }
            .overlay(alignment: .topTrailing) {
                if player.current != nil {
                    Button("Track Info", systemImage: "info") { flipped = true }
                        .labelStyle(.iconOnly)
                        .buttonStyle(GlyphButtonStyle(size: 32, onGlass: true))
                        .padding(10)
                        .opacity(hovering ? 1 : 0)
                        .animation(.easeOut(duration: 0.15), value: hovering)
                        .help("Show track, album, and artist details")
                }
            }
    }
}

/// Reusable Track / Album / Artist details card for both Now Playing's flipped artwork and the Mini Player.
struct ArtworkInfoSheet: View {
    let extras: SongExtras
    let systemColorScheme: ColorScheme
    let isPresented: Bool
    var compact = false
    var cornerRadius: CGFloat = 12
    let onClose: () -> Void

    @Environment(Player.self) private var player
    @State private var tab = ArtworkInfoTab.track
    @State private var queuedNextIDs: [String] = []

    var body: some View {
        let closeSize: CGFloat = compact ? 24 : 32
        let closePad: CGFloat = compact ? 8 : 10
        VStack(alignment: .leading, spacing: compact ? 8 : 10) {
            HStack {
                Spacer(minLength: 0)
                Picker("Details", selection: $tab) {
                    ForEach(ArtworkInfoTab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(compact ? .small : .large)
                .fixedSize()
                .tint(systemColorScheme == .dark ? .white.opacity(0.22) : .black.opacity(0.12))
                Spacer(minLength: 0)
            }
            .frame(minHeight: closeSize)
            .padding(.horizontal, closeSize + closePad)
            ScrollView {
                tabContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 2)
            }
            .contentMargins(.vertical, 8, for: .scrollIndicators)
        }
        .padding(.top, closePad)
        .padding(.horizontal, compact ? 10 : 14)
        .padding(.bottom, compact ? 10 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: .rect(cornerRadius: cornerRadius))
        .overlay(alignment: .topTrailing) {
            Button("Show Artwork", systemImage: "xmark", action: onClose)
                .labelStyle(.iconOnly)
                .font(compact ? .system(size: 11, weight: .semibold) : .body)
                .buttonStyle(GlyphButtonStyle(size: closeSize, onGlass: true))
                .padding(closePad)
                .help("Back to artwork")
        }
        .overlay {
            if cornerRadius > 0 {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(.separator.opacity(0.6))
            }
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
        .foregroundStyle(.primary)
        .environment(\.colorScheme, systemColorScheme)
        .task(id: "\(isPresented)-\(tab.rawValue)-\(player.current?.videoID ?? "")") {
            guard isPresented else { return }
            await loadActiveTab()
        }
        .onChange(of: player.current?.videoID) { _, _ in queuedNextIDs = [] }
    }
}

// MARK: Tabs

extension ArtworkInfoSheet {
    @ViewBuilder private var tabContent: some View {
        switch tab {
        case .track:
            trackDetails
        case .album:
            albumDetails
        case .artist:
            artistDetails
        }
    }

    @ViewBuilder private var trackDetails: some View {
        let song = player.current
        let description = extras.trackDescription(for: song?.videoID)
        VStack(alignment: .leading, spacing: 8) {
            if let song {
                Text(song.title).font(.headline)
                Text(song.artist).font(.subheadline).foregroundStyle(.secondary)
            }
            switch description {
            case .success(let text?)?:
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            case .failure(let error)?:
                Text(error.localizedDescription).font(.callout).foregroundStyle(.secondary)
            case nil where song != nil:
                ProgressView().controlSize(.small).padding(.top, 8)
            default:
                Text("No track credits or copyright available.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var albumDetails: some View {
        let song = player.current
        let details = extras.albumDetails(for: song?.videoID)
        VStack(alignment: .leading, spacing: 8) {
            switch details {
            case .success(let page?)?:
                Text(page.title).font(.headline)
                if !page.subtitle.isEmpty {
                    Text(page.subtitle.replacingOccurrences(of: " • ", with: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let summary = page.summary, !summary.isEmpty {
                    Text(summary.replacingOccurrences(of: " • ", with: " · "))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let description = page.description, !description.isEmpty {
                    Text(description)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if !page.tracks.isEmpty {
                    albumTrackList(page)
                        .padding(.top, 4)
                }
            case .failure(let error)?:
                Text(error.localizedDescription).font(.callout).foregroundStyle(.secondary)
            case nil where song?.albumID != nil:
                ProgressView().controlSize(.small).padding(.top, 8)
            default:
                if let album = song?.album, !album.isEmpty {
                    Text(album).font(.headline)
                }
                Text("No album details available.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var artistDetails: some View {
        let song = player.current
        let relatedAbout: String? = if case .success(let page?)? = extras.related(for: song?.videoID) {
            page.about
        } else {
            nil
        }
        let artistPage: ArtistPage? = if case .success(let page?)? = extras.artistDetails(for: song?.videoID) {
            page
        } else {
            nil
        }
        let bio = relatedAbout ?? artistPage?.bio
        VStack(alignment: .leading, spacing: 8) {
            if let name = artistPage?.name ?? song?.artist {
                Text(name).font(.headline)
            }
            let stats = [artistPage?.audience, artistPage?.subscribers.map { "\($0) subscribers" }]
                .compactMap(\.self)
                .joined(separator: " · ")
            if !stats.isEmpty {
                Text(stats).font(.subheadline).foregroundStyle(.secondary)
            }
            if let bio, !bio.isEmpty {
                Text(bio)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } else if extras.artistDetails(for: song?.videoID) == nil && song?.artistID != nil {
                ProgressView().controlSize(.small).padding(.top, 8)
            } else {
                Text("No artist bio available.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            let albums = artistPage.map(Self.discography) ?? []
            if !albums.isEmpty {
                artistDiscography(albums)
                    .padding(.top, 4)
            }
        }
    }

    private func artistDiscography(_ albums: [AlbumCard]) -> some View {
        let thumbSize: CGFloat = compact ? 64 : 84
        return VStack(alignment: .leading, spacing: 6) {
            Text("Discography")
                .font(.subheadline.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(albums, id: \.browseID) { album in
                        Button { playAlbum(album) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                ArtworkView(url: album.thumbnails.last?.url.artwork(size: 240))
                                    .frame(width: thumbSize, height: thumbSize)
                                    .clipShape(.rect(cornerRadius: 8))
                                Text(album.title)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                if !album.subtitle.isEmpty {
                                    Text(album.subtitle.replacingOccurrences(of: " • ", with: " · "))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: thumbSize, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .help("Play \(album.title)")
                    }
                }
            }
        }
    }

    private func playAlbum(_ album: AlbumCard) {
        Task {
            guard let page = try? await ytm.collection(album.browseID),
                  !page.tracks.isEmpty else { return }
            player.play(page.tracks.map(QueueItem.init), startingAt: 0, from: page.title)
        }
    }

    private static func discography(_ page: ArtistPage) -> [AlbumCard] {
        var seen: Set<String> = []
        return page.shelves.flatMap(\.items).compactMap { item -> AlbumCard? in
            guard case .album(let album) = item, seen.insert(album.browseID).inserted else { return nil }
            return album
        }
    }

    private func albumTrackList(_ page: CollectionPage) -> some View {
        let counts = page.tracks.map { Self.parsePlayCount($0.plays) }
        let maxPlays = page.tracks.count > 1 ? counts.compactMap(\.self).max() : nil
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(page.tracks.indices, id: \.self) { index in
                let track = page.tracks[index]
                let isCurrent = track.videoID == player.current?.videoID
                let isTop = maxPlays != nil && counts[index] == maxPlays
                Button {
                    queueTrackNext(track)
                } label: {
                    HStack(spacing: 8) {
                        Group {
                            if isCurrent {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.tint)
                            } else {
                                Text("\(index + 1)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(isTop ? .primary : .secondary)
                            }
                        }
                        .frame(width: 18, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text(track.title)
                                    .font(.callout)
                                    .fontWeight(isTop || isCurrent ? .semibold : .regular)
                                    .lineLimit(1)
                                if isTop {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if let plays = track.plays {
                                Text(plays)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 6)
                        if let duration = track.duration {
                            Text(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        isTop ? AnyShapeStyle(.primary.opacity(0.08)) : AnyShapeStyle(.clear),
                        in: .rect(cornerRadius: 8)
                    )
                    .contentShape(.rect(cornerRadius: 8))
                }
                .buttonStyle(RowButtonStyle(isSelected: isCurrent))
                .contextMenu { SongMenu(track: track) }
            }
        }
    }

    /// Queues clicked album tracks right after the current song, in the order clicked: after the run of
    /// ones queued here that's still there (read from the queue, so removed ones don't count), once each.
    private func queueTrackNext(_ track: Track) {
        let after = (player.index ?? -1) + 1
        let run = player.queue[after...].prefix { queuedNextIDs.contains($0.videoID) }
        guard !run.contains(where: { $0.videoID == track.videoID }) else { return }
        queuedNextIDs.append(track.videoID)
        player.insert(QueueItem(track), at: after + run.count)
    }

    private static func parsePlayCount(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let token = raw.split(separator: " ").first.map(String.init) ?? raw
        let cleaned = token.replacingOccurrences(of: ",", with: "")
        let multiplier: Double = switch cleaned.last {
        case "K", "k": 1_000
        case "M", "m": 1_000_000
        case "B", "b": 1_000_000_000
        default: 1
        }
        let number = multiplier == 1 ? cleaned : String(cleaned.dropLast())
        return Double(number).map { $0 * multiplier }
    }

    private func loadActiveTab() async {
        let song = player.current
        switch tab {
        case .track:
            await extras.loadTrackDescription(for: song?.videoID)
        case .album:
            await extras.loadAlbumDetails(for: song)
        case .artist:
            await extras.loadRelated(for: song)
            await extras.loadArtistDetails(for: song)
        }
    }
}
