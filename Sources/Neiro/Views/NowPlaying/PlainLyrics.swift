import SwiftUI
import YTMKit

/// Untimed lyrics: every line alike, nothing to follow.
struct PlainLyrics: View {
    let lyrics: Lyrics
    let textSize: LyricsTextSize
    /// The mini player's are 2/3 the size, its room between lines too.
    var scale: CGFloat = 1
    /// Room either side of the lines.
    var inset: CGFloat = 24

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: textSize.scaled(16) * scale) {
                ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { _, line in
                    // The empty line between verses: a little more room, not a whole line's.
                    Text(line.text).frame(height: line.text.isEmpty ? textSize.scaled(8) * scale : nil)
                }
                .font(.system(size: textSize.points * scale, weight: .bold))
                .lineSpacing(textSize.scaled(6) * scale)
                if let source = lyrics.source {
                    LyricsSource(source: source)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, inset)
            .padding(.vertical, 22 * scale)
        }
        .contentMargins(.vertical, scale == 1 ? WindowChrome.panelCornerRadius : 0, for: .scrollIndicators)
    }
}
