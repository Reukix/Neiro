import SwiftUI
import UIKit
import YTMKit

/// Interactive Lyric Poster Card creator letting users pick 1–6 lyric lines, preview a fluid
/// album-palette gradient poster card, and share or save it at crisp 3x Retina resolution.
struct LyricShareSheet: View {
    let song: QueueItem
    let lyrics: Lyrics

    @Environment(ThemeStore.self) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var selectedIndices: Set<Int> = []
    @State private var includeTranslation = true
    @State private var palette: AmbientPalette = .fallback
    @State private var artworkImage: UIImage?
    @State private var renderedPoster: UIImage?

    private var nonEmptyLines: [(offset: Int, line: Lyrics.Line)] {
        lyrics.lines.enumerated().compactMap { offset, line in
            line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : (offset: offset, line: line)
        }
    }

    private var orderedSelectedLines: [Lyrics.Line] {
        selectedIndices.sorted().compactMap { idx in
            lyrics.lines.indices.contains(idx) ? lyrics.lines[idx] : nil
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Live poster preview (capped vertically so selecting 5–6 bilingual lines never crushes the list)
                let posterPreview = LyricPosterCard(
                    song: song,
                    lines: orderedSelectedLines,
                    includeTranslation: includeTranslation,
                    palette: palette,
                    artworkImage: artworkImage
                )
                .frame(maxWidth: 320)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

                ViewThatFits(in: .vertical) {
                    posterPreview
                    ScrollView(.vertical, showsIndicators: true) {
                        posterPreview
                    }
                }
                .frame(maxHeight: 300)

                Divider()

                // Selectable lyrics list
                List {
                    Section {
                        Toggle("Include Translation", isOn: $includeTranslation)
                    }

                    Section("Tap up to 6 lines") {
                        ForEach(nonEmptyLines, id: \.offset) { entry in
                            let chosen = selectedIndices.contains(entry.offset)
                            Button {
                                toggleSelection(entry.offset)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(chosen ? theme.accent : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.line.text)
                                            .font(.subheadline.weight(chosen ? .semibold : .regular))
                                            .foregroundStyle(.primary)
                                        if includeTranslation, let trans = entry.line.translation, !trans.isEmpty {
                                            Text(trans)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("Share Lyrics Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let renderedPoster {
                        ShareLink(
                            item: Image(uiImage: renderedPoster),
                            preview: SharePreview("\(song.title) — \(song.artist)", image: Image(uiImage: renderedPoster))
                        ) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .disabled(orderedSelectedLines.isEmpty)
                    }
                }
            }
            .task {
                if selectedIndices.isEmpty {
                    let initial = nonEmptyLines.prefix(3).map(\.offset)
                    selectedIndices = Set(initial)
                }
                let (pal, _) = await AmbientPaletteCache.shared.palette(for: song.artworkURL)
                palette = pal
                if let url = song.artworkURL {
                    artworkImage = await ArtworkImageCache.shared.image(for: url, pixels: 544)
                }
                rerenderPoster()
            }
            .onChange(of: selectedIndices) { rerenderPoster() }
            .onChange(of: includeTranslation) { rerenderPoster() }
        }
    }

    private func toggleSelection(_ idx: Int) {
        if selectedIndices.contains(idx) {
            selectedIndices.remove(idx)
        } else if selectedIndices.count < 6 {
            selectedIndices.insert(idx)
        }
    }

    private func rerenderPoster() {
        guard !orderedSelectedLines.isEmpty else {
            renderedPoster = nil
            return
        }
        let card = LyricPosterCard(
            song: song,
            lines: orderedSelectedLines,
            includeTranslation: includeTranslation,
            palette: palette,
            artworkImage: artworkImage
        )
        .frame(width: 360)

        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        renderedPoster = renderer.uiImage
    }
}

private struct LyricPosterCard: View {
    let song: QueueItem
    let lines: [Lyrics.Line]
    let includeTranslation: Bool
    let palette: AmbientPalette
    let artworkImage: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Group {
                    if let artworkImage {
                        Image(uiImage: artworkImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Rectangle().fill(.white.opacity(0.15))
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.28), radius: 8, y: 4)

                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title)
                        .font(.headline.bold())
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(song.artist)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }

            VStack(alignment: .leading, spacing: 10) {
                if lines.isEmpty {
                    Text("Select lyrics below")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.6))
                } else {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(line.text)
                                .font(.title3.bold())
                                .foregroundStyle(.white)
                                .fixedSize(horizontal: false, vertical: true)
                            if includeTranslation, let trans = line.translation, !trans.isEmpty {
                                Text(trans)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.78))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }

            HStack {
                Image(systemName: "waveform")
                    .font(.caption2.bold())
                Text("Neiro")
                    .font(.caption.weight(.semibold))
                Spacer()
            }
            .foregroundStyle(.white.opacity(0.62))
        }
        .padding(22)
        .background {
            MeshGradient(
                width: 3,
                height: 3,
                points: [
                    SIMD2(0, 0), SIMD2(0.5, 0), SIMD2(1, 0),
                    SIMD2(0, 0.5), SIMD2(0.5, 0.5), SIMD2(1, 0.5),
                    SIMD2(0, 1), SIMD2(0.5, 1), SIMD2(1, 1),
                ],
                colors: palette.colors,
                smoothsColors: true
            )
            .overlay(Color.black.opacity(0.18))
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
    }
}
