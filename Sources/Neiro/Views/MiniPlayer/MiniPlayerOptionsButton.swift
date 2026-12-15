import SwiftUI

/// ⋯: the mini player's menu, from a small round button.
struct MiniPlayerOptionsButton: View {
    var size: CGFloat = 24
    var onGlass = true

    var body: some View {
        Menu {
            MiniPlayerMenu()
        } label: {
            Label("Mini Player Options", systemImage: "ellipsis")
        }
        .labelStyle(.iconOnly)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(GlyphButtonStyle(size: size, onGlass: onGlass))
    }
}
