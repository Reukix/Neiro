import SwiftUI

/// A crossfade curve to pick, drawn as paired bars: the song ending (grey) and the next one (accent)
/// at each step of the fade.
struct CurveTile: View {
    let curve: FadeCurve
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        SettingsTile(title: curve.title, isSelected: isSelected, size: CGSize(width: 84, height: 50), action: action) {
            HStack(alignment: .bottom, spacing: 1) {
                ForEach(0..<14, id: \.self) { step in
                    let gains = Crossfade.gains(at: Double(step) / 13, curve: curve)
                    bar(gains.out, AnyShapeStyle(.secondary))
                    bar(gains.in, AnyShapeStyle(.tint))
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .background(.background)
        }
    }

    private func bar(_ gain: Float, _ style: AnyShapeStyle) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: 1, topTrailingRadius: 1)
            .fill(style)
            .frame(maxWidth: .infinity)
            .frame(height: max(2, 38 * Double(gain)))
    }
}

extension FadeCurve {
    var title: LocalizedStringResource {
        switch self {
        case .equalPower: "Equal power"
        case .linear: "Linear"
        case .sCurve: "S-curve"
        }
    }

    /// What you'll hear, for the line under Curve.
    var summary: LocalizedStringResource {
        switch self {
        case .equalPower:
            """
            Equal power: the two songs’ loudness together stays steady through the fade, \
            with no dip in the middle. Right for most music.
            """
        case .linear:
            """
            Linear: each song’s volume moves in a straight line. Halfway, both are at half volume, \
            so the music dips a little.
            """
        case .sCurve:
            "S-curve: each song holds its volume longer, then they swap quickly in the middle, like a DJ’s mix."
        }
    }
}

extension FadeStart {
    var title: LocalizedStringResource {
        switch self {
        case .smart: "Smart"
        case .fixed: "Fixed time"
        }
    }
}
