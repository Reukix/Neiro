import SwiftUI

/// Marks a live stream where there's little room: a red dot before the artist.
struct LiveDot: View {
    var body: some View {
        Circle()
            .fill(.red)
            .frame(width: 6, height: 6)
            .accessibilityElement()
            .accessibilityLabel("Live")
    }
}
