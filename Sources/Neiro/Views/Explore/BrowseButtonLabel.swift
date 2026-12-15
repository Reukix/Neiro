import SwiftUI
import YTMKit

/// One button's face: Explore's own with its icon in the accent, a mood or genre with its colour
/// as a dot. Both are decoration: the title says it all.
struct BrowseButtonLabel: View {
    let button: BrowseButton
    let isNav: Bool

    var body: some View {
        HStack(spacing: 10) {
            if isNav {
                Image(systemName: symbol).foregroundStyle(.tint).accessibilityHidden(true)
            } else {
                Circle().fill(Color(argb: button.color)).frame(width: 8, height: 8).accessibilityHidden(true)
            }
            Text(button.title).fontWeight(isNav ? .semibold : .medium).lineLimit(1)
        }
        .padding(.horizontal, isNav ? 16 : 14)
        .frame(maxWidth: .infinity, minHeight: isNav ? 44 : 40, alignment: .leading)
    }

    private var symbol: String {
        switch button.icon {
        case "MUSIC_NEW_RELEASE": "sparkles"
        case "TRENDING_UP": "chart.line.uptrend.xyaxis"
        case "STICKER_EMOTICON": "face.smiling"
        default: "music.note"
        }
    }
}

extension Color {
    /// 0xAARRGGBB, as YouTube Music sends a mood's colour; secondary when there's none.
    init(argb: UInt32?) {
        guard let argb else { self = .secondary; return }
        self.init(red: Double(argb >> 16 & 0xFF) / 255, green: Double(argb >> 8 & 0xFF) / 255,
                  blue: Double(argb & 0xFF) / 255)
    }
}
