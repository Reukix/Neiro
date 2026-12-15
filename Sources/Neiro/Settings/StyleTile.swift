import SwiftUI

/// A small picture of the window with the player where this style puts it.
struct StyleTile: View {
    let style: PlayerStyle
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        SettingsTile(title: style.title, isSelected: isSelected, action: action) {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [.orange, .pink, .indigo],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle().fill(.white.opacity(0.38)).frame(width: 17)
                Rectangle().fill(.white.opacity(0.18)).frame(height: 10).padding(.leading, 17)
                RoundedRectangle(cornerRadius: 2).fill(.white).shadow(radius: 1, y: 1)
                    .frame(width: marker.width, height: marker.height)
                    .offset(x: marker.minX, y: marker.minY)
            }
        }
    }

    private var marker: CGRect {
        switch style {
        case .toolbar: CGRect(x: 31, y: 2, width: 24, height: 6)
        case .bar: CGRect(x: 21, y: 34, width: 42, height: 7)
        case .sidebar: CGRect(x: 2, y: 29, width: 13, height: 13)
        }
    }
}
