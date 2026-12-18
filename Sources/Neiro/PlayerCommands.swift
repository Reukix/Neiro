import AppKit
import SwiftUI
import WebKit

/// The Controls menu, and View › Show Sidebar.
extension FocusedValues {
    @Entry var nowPlaying: Binding<Bool>?
    @Entry var showsSidebar: Binding<Bool>?
}

struct PlayerCommands: Commands {
    let player: Player
    let account: Account
    @FocusedValue(\.nowPlaying) private var nowPlaying
    @FocusedValue(\.showsSidebar) private var showsSidebar
    @FocusedValue(\.newPlaylist) private var newPlaylist
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Controls") {
            @Bindable var player = player
            Button(player.isPlaying ? "Pause" : "Play", action: player.togglePlay)
            Button("Next", action: player.next).keyboardShortcut(.rightArrow)
            Button("Previous", action: player.previous).keyboardShortcut(.leftArrow)
            Divider()
            Toggle("Shuffle", isOn: $player.isShuffled)
            Menu("Repeat") {
                Picker("Repeat", selection: $player.repeatMode) {
                    Text("Off").tag(RepeatMode.off)
                    Text("All").tag(RepeatMode.all)
                    Text("One").tag(RepeatMode.one)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Divider()
            Button(nowPlaying?.wrappedValue == true ? "Close Now Playing" : "Now Playing") {
                nowPlaying?.wrappedValue.toggle()
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(nowPlaying == nil)
            Divider()
            Button("Save Queue as Playlist…") {
                newPlaylist?.wrappedValue = .queue(player.queue, source: player.source)
            }
            .disabled(newPlaylist == nil || player.queue.isEmpty || !account.isSignedIn)
        }
        CommandGroup(replacing: .sidebar) {
            Button(showsSidebar?.wrappedValue == false ? "Show Sidebar" : "Hide Sidebar") {
                showsSidebar?.wrappedValue.toggle()
            }
            .keyboardShortcut("s", modifiers: [.command, .control])
            .disabled(showsSidebar == nil)
        }
        CommandGroup(before: .windowList) {
            Button(MainWindow.title) { MainWindow.show(openWindow) }
                .keyboardShortcut("0")
            Button("Switch to Mini Player") { MiniPlayer.show(openWindow) }
                .keyboardShortcut("m", modifiers: [.command, .option])
            // Its ⋯ menu, for keyboard and Voice Control: the controls on the cover only show on hover.
            Menu("Mini Player") { MiniPlayerMenu() }
            Divider()
        }
    }
}

/// Space plays and pauses, as in Music, except while you're typing (a search field takes it).
/// A menu shortcut can't tell the two apart, so this is a local key monitor.
@MainActor
enum SpaceToPlay {
    private static var monitor: Any?

    static func install(_ player: Player) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let responder = event.window?.firstResponder
            let typingInText = responder is NSText || (responder as? NSView)?.isDescendant(ofWebView: true) == true
            guard event.keyCode == 49,   // space
                  modifiers.isEmpty,
                  !typingInText else { return event }
            player.togglePlay()
            return nil
        }
    }
}

private extension NSView {
    func isDescendant(ofWebView _: Bool) -> Bool {
        var current: NSView? = self
        while let view = current {
            if view is WKWebView { return true }
            current = view.superview
        }
        return false
    }
}
