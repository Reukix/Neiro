import SwiftUI

/// Marks a live stream where a song shows its times: red, with LIVE in white.
struct LiveTag: View {
    /// Now Playing's, under its larger bar.
    var large = false

    var body: some View {
        Text("LIVE")
            .font(.system(size: large ? 10.5 : 9.5, weight: .bold))
            .tracking(0.5)
            .foregroundStyle(.white)
            .padding(.horizontal, large ? 6 : 5)
            .frame(height: large ? 17 : 15)
            .background(.red, in: .rect(cornerRadius: 4))
            .accessibilityLabel("Live")
    }
}
