import SwiftUI

/// The sidebar's playlists on their way, after launch or sign-in: rows of grey bars where the names will be, a soft
/// light passing over them; still under Reduce Motion.
struct PlaylistRowsLoading: View {
    /// Names of a few lengths, as a library's are.
    private static let widths: [CGFloat] = [104, 138, 82, 120, 96, 146, 72]

    var body: some View {
        bars
            .shimmering()
            .foregroundStyle(.fill.tertiary)
            .accessibilityElement()
            .accessibilityLabel("Loading playlists")
    }

    /// A row each, sized and spaced as the sidebar's own: the icon's place, then the name's.
    private var bars: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Self.widths.indices, id: \.self) { row in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4).frame(width: 16, height: 16).frame(width: 18)
                    RoundedRectangle(cornerRadius: 4).frame(width: Self.widths[row], height: 10)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            }
        }
    }
}
