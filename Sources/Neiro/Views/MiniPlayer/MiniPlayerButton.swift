import SwiftUI

/// Switch to Mini Player, beside Up Next in the main window and in Now Playing's title bar.
struct MiniPlayerButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Switch to Mini Player", systemImage: "pip") { MiniPlayer.show(openWindow) }
            .help("Switch to Mini Player (⌥⌘M)")
    }
}
