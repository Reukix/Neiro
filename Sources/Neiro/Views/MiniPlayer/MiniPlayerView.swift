import AppKit
import SwiftUI

/// The mini player: a small window you can keep (Window › Switch to Mini Player, ⌥⌘M). The cover,
/// the cover with Up Next or the lyrics, or a strip; its ⋯ menu and right-click switch between them,
/// keep it on top and put it on every Space.
struct MiniPlayerView: View {
    @AppStorage("miniPlayerForm") private var form = MiniPlayerForm.cover
    @AppStorage("miniPlayerKeepsOnTop") private var keepsOnTop = true
    @AppStorage("miniPlayerOnAllSpaces") private var onAllSpaces = true
    @AppStorage("liquidGlass") private var liquidGlass = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// A hidden title bar still adds its height above the content (32 pt on macOS 26). Leaving it out
    /// of the content's height makes the window the form's size, the form running up under the bar.
    private static let titleBar = NSWindow.frameRect(forContentRect: .zero, styleMask: .titled).height

    var body: some View {
        let size = form.size
        Color.clear
            .frame(width: size.width, height: size.height - Self.titleBar)
            .background {
                Group {
                    switch form {
                    case .cover: MiniPlayerCover()
                    case .coverWithPanel: MiniPlayerTall()
                    case .strip: MiniPlayerStrip()
                    }
                }
                .ignoresSafeArea()
            }
            .resizeAnchoredTopTrailing()   // it opens top right: switching forms keeps it on screen
            .background { MiniPlayerWindowStyle(keepsOnTop: keepsOnTop, onAllSpaces: onAllSpaces) }
            .contextMenu { MiniPlayerMenu() }
            .containerBackground(glass ? AnyShapeStyle(.thinMaterial) : AnyShapeStyle(.windowBackground), for: .window)
    }

    private var glass: Bool { liquidGlass && !reduceTransparency }
}
