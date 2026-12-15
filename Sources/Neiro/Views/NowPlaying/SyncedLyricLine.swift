import SwiftUI
import YTMKit

/// One timed line: white when it's being sung, else white at 40% and blurred by how far it is
/// from that one (the design's min(2, distance × 0.6) pt). Clicking it plays the song from it.
struct SyncedLyricLine: View {
    let line: Lyrics.Line
    let isCurrent: Bool
    /// Lines away from the one being sung.
    let distance: Int
    let textSize: LyricsTextSize
    var scale: CGFloat = 1
    /// Per-song timing offset in seconds, subtracted when seeking.
    var offset: Double = 0
    /// Called after seeking so the container can resume auto-following immediately.
    var onSeek: () -> Void = {}
    @Environment(Player.self) private var player
    @AppStorage("showLyricsTranslation") private var showsTranslation = true

    var body: some View {
        Button(action: seek) {
            VStack(alignment: .leading, spacing: textSize.scaled(4) * scale) {
                // An empty line is a pause: a little room, not a whole line's.
                Text(line.text)
                    .font(.system(size: textSize.points * scale, weight: .bold))
                    .lineSpacing(textSize.scaled(6) * scale)
                    .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.4))
                    .frame(height: line.text.isEmpty ? textSize.scaled(8) * scale : nil)
                if showsTranslation, let translation = line.translation, !translation.isEmpty {
                    Text(translation)
                        .font(.system(size: textSize.points * scale * 0.68, weight: .medium))
                        .lineSpacing(textSize.scaled(4) * scale)
                        .foregroundStyle(.white.opacity(isCurrent ? 0.78 : 0.3))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .blur(radius: isCurrent ? 0 : min(2, Double(distance) * 0.6))
        .accessibilityHint("Plays the song from this line")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityHidden(line.text.isEmpty)
    }

    private func seek() {
        if let start = line.start {
            onSeek()
            player.seek(to: max(0, start - offset))
        }
    }
}
