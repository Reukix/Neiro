import AppKit
import SwiftUI

enum MenuBarTab: String, CaseIterable, Identifiable {
    case lyrics
    case upNext

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .lyrics: "Lyrics"
        case .upNext: "Up Next"
        }
    }
}

/// The menu bar popover: current song header, timeline scrubber, full playback & volume controls,
/// a tabbed Lyrics / Up Next panel, and quick settings rows.
struct MenuBarPlayer: View {
    @Environment(Player.self) private var player
    @Environment(UpdateChecker.self) private var updates
    @Environment(\.openWindow) private var openWindow
    @AppStorage("menuBarTab") private var tab = MenuBarTab.lyrics

    var body: some View {
        let upcoming = Array(player.queue.dropFirst((player.index ?? -1) + 1).prefix(8))
        VStack(alignment: .leading, spacing: 10) {
            MenuBarSong()
            PlaybackTimeline(thickness: 4)
                .disabled(player.current == nil)
            MenuBarTransport()

            Divider()

            Picker("Show", selection: $tab) {
                ForEach(MenuBarTab.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch tab {
                case .lyrics: MenuBarLyrics()
                case .upNext: MenuBarUpNext(items: upcoming)
                }
            }
            .frame(height: 176)
            .background(.fill.quaternary, in: .rect(cornerRadius: 10))

            Divider()

            VStack(spacing: 0) {
                MenuBarDisplayMenu()
                MenuBarLyricsSourceMenu()
                CrossfadeMenu()
                SleepTimerMenu()
                Button(action: openMain) {
                    MenuRowLabel(title: "Open Neiro") { Text("⌘0") }
                }
                .keyboardShortcut("0")
                if let release = updates.available {
                    let installing = updates.installState == .installing
                    Button(action: openUpdate) {
                        MenuRowLabel(title: installing ? "Installing v\(release.version)…"
                                                       : "Update to v\(release.version)…") {}
                    }
                    .disabled(installing)
                }
                Button(action: quit) {
                    MenuRowLabel(title: "Quit Neiro") { Text("⌘Q") }
                }
                .keyboardShortcut("q")
            }
            .buttonStyle(MenuRowStyle())
        }
        .padding(12)
        .frame(width: 340)
        .background(MenuBarPanelPlacement())
        .onAppear(perform: updates.markSeen)
    }

    private func openMain() { MainWindow.show(openWindow) }

    private func openUpdate() { UpdateWindow.show(openWindow) }

    private func quit() { NSApp.terminate(nil) }
}
