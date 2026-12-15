import SwiftUI

/// The crossfade, drawn as on the website: the song that's ending (grey) hands over to the next one
/// (accent) across the fade, on a 24-second stretch shaped by Length, Start the fade and Curve. Fixed
/// fades over the song's quiet last seconds; Smart fades sooner, where the music ends. The waveforms
/// are illustrations, not the songs' audio.
struct CrossfadePreview: View {
    let settings: CrossfadeSettings
    let outgoing: QueueItem?
    let incoming: QueueItem?

    private static let span = 24.0, pitch = 5.0

    var body: some View {
        let fade = settings.length / Self.span, start = settings.start == .smart ? 0.34 : 0.4
        let quietTail = settings.start == .fixed
        Canvas { context, size in
            let lane = CGRect(x: 0, y: 34, width: size.width, height: size.height - 68)
            let band = CGRect(x: size.width * start, y: 26, width: size.width * fade, height: size.height - 52)
            context.fill(Path(roundedRect: band, cornerRadius: 4), with: .style(.tint.opacity(0.09)))
            for x in [band.minX, band.maxX] {
                var edge = Path()
                edge.addLines([CGPoint(x: x, y: band.minY), CGPoint(x: x, y: band.maxY)])
                context.stroke(edge, with: .style(.tint.opacity(0.6)),
                               style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            }
            // Bars sit on a fixed grid, so changing Length moves the fade, not the waveforms.
            for i in 0..<Int(band.maxX / Self.pitch) {
                let x = Double(i) * Self.pitch, t = (x - band.minX) / band.width
                let tail = quietTail && t > 0.55 ? 0.35 : 1   // Fixed: the outro's quiet bit is inside the fade
                let bar = Bar(x: x, height: Self.wave(i, 1.7) * Double(gains(t).out) * tail,
                              opacity: 1 - max(0, t) * 0.55)
                bar.draw(in: &context, lane: lane, style: .secondary)
            }
            for j in 0..<Int((size.width - band.minX) / Self.pitch) {
                let x = band.minX + Double(j) * Self.pitch, t = (x - band.minX) / band.width
                let bar = Bar(x: x, height: Self.wave(j + 9, 1.3) * max(0.06, Double(gains(t).in)),
                              opacity: 0.35 + min(1, t) * 0.65)
                bar.draw(in: &context, lane: lane, style: .tint)
            }
        }
        .overlay {
            // One overlay, so the song's name stops short of the fade and the pill never covers it.
            GeometryReader { geo in
                let width = geo.size.width
                SongLabel(role: "Song out", song: outgoing, placeholder: "This song")
                    .frame(width: max(0, width * start - 8), alignment: .leading)
                pill
                    .fixedSize()
                    .frame(minWidth: width * fade)   // centred over the fade when it fits
                    .padding(.leading, width * start)   // never left of it
            }
        }
        .overlay(alignment: .bottomTrailing) {
            SongLabel(role: "Song in", song: incoming, placeholder: "Next song", trailing: true)
                .frame(maxWidth: 200, alignment: .trailing)
        }
        .frame(height: 132)
        .opacity(settings.enabled ? 1 : 0.4)
        .animation(.easeOut(duration: 0.3), value: settings.enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(accessibilityText)
    }

    private var pill: some View {
        Group {
            if settings.enabled {
                Text("\(Int(settings.length)) s · \(Text(settings.start.title)) · \(Text(settings.curve.title))")
            } else {
                Text("Crossfade off")
            }
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .foregroundStyle(.background)
        .background(.primary, in: .capsule)
    }

    private func gains(_ t: Double) -> (out: Float, in: Float) {
        Crossfade.gains(at: t, curve: settings.curve)
    }

    /// A made-up waveform: 30–98% tall.
    private static func wave(_ i: Int, _ k: Double) -> Double {
        let i = Double(i)
        return 0.3 + 0.68 * abs(sin(i * k) * cos(i * 0.37))
    }

    private var accessibilityText: String {
        guard settings.enabled else { return String(localized: "Crossfade is off") }
        let from = outgoing?.title ?? String(localized: "This song")
        let to = incoming?.title ?? String(localized: "the next song")
        let length = Duration.seconds(settings.length).formatted(.units(allowed: [.seconds], width: .wide))
        let start = String(localized: settings.start.title), curve = String(localized: settings.curve.title)
        return String(localized: "\(from) fades into \(to) over \(length), \(start), \(curve)")
    }
}

extension CrossfadePreview {

/// One bar of a made-up waveform, `height` (0…1) of its lane, centred on it.
fileprivate struct Bar {
    let x: Double, height: Double, opacity: Double

    func draw(in context: inout GraphicsContext, lane: CGRect, style: some ShapeStyle) {
        let h = lane.height * max(0.04, height)
        var bar = context
        bar.opacity = opacity
        bar.fill(Path(roundedRect: CGRect(x: x, y: lane.midY - h / 2, width: 3, height: h), cornerRadius: 1.5),
                 with: .style(style))
    }
}

/// "SONG OUT" or "SONG IN" over the song's name, beside its cover.
fileprivate struct SongLabel: View {
    let role: LocalizedStringResource
    let song: QueueItem?
    let placeholder: LocalizedStringResource
    var trailing = false

    var body: some View {
        HStack(spacing: 7) {
            if !trailing { cover }
            VStack(alignment: trailing ? .trailing : .leading, spacing: 0) {
                Text(role)
                    .textCase(.uppercase)
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Group {
                    if let song { Text(verbatim: song.title) } else { Text(placeholder) }
                }
                .font(.caption.bold())
                .lineLimit(1)
            }
            if trailing { cover }
        }
    }

    private var cover: some View {
        ArtworkView(url: song?.artworkURL)
            .frame(width: 22, height: 22)
            .clipShape(.rect(cornerRadius: 4))
    }
}
}
