import SwiftUI

/// Where the lyrics are from, small under them ("Source: Musixmatch", "LRCLib").
struct LyricsSource: View {
    let source: String

    var body: some View {
        Text(LocalizedStringKey(source))
            .font(.callout.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.top, 8)
    }
}
