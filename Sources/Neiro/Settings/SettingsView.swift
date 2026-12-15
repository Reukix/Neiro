import AppKit
import SwiftUI
import YTMKit

/// The Settings scene: toolbar tabs, each a grouped Form of stock controls.
struct SettingsView: View {
    enum Pane: String { case general, appearance, playback, sound, lyrics, downloads, account, advanced }

    @AppStorage("settingsTab") private var tab = Pane.appearance
    @FocusState private var paneHasFocus: Bool

    var body: some View {
        TabView(selection: $tab) {
            Tab("General", systemImage: "gearshape", value: .general) { GeneralPane() }
            Tab("Appearance", systemImage: "circle.lefthalf.filled", value: .appearance) { AppearancePane() }
            Tab("Playback", systemImage: "waveform", value: .playback) { PlaybackPane() }
            Tab("Sound", systemImage: "speaker.wave.2", value: .sound) { SoundPane() }
            Tab("Lyrics", systemImage: "quote.bubble", value: .lyrics) { LyricsPane() }
            Tab("Downloads", systemImage: "arrow.down.to.line", value: .downloads) { DownloadsPane() }
            Tab("Accounts", systemImage: "person.crop.circle", value: .account) { AccountPane() }
            Tab("Advanced", systemImage: "gearshape.2", value: .advanced) { AdvancedPane() }
        }
        .frame(width: 600)
        // The window's first focus, and again on each pane: with keyboard navigation on, the first
        // control (Appearance's Toolbar tile) took it, and its ring read as a second selection.
        // Tab still moves through the controls, ring and all.
        .focusable()
        .focusEffectDisabled()
        .focused($paneHasFocus)
        .onChange(of: tab, initial: true) { paneHasFocus = true }
    }
}

private struct DownloadsPane: View {
    @AppStorage("downloadFolder") private var folder = Downloads.defaultFolder.path(percentEncoded: false)
    @AppStorage("downloadLyrics") private var savesLyrics = true
    @AppStorage("keepPlaylistsDownloaded") private var keepsPlaylists = true

    var body: some View {
        Form {
            Section {
                LabeledContent("Save to") {
                    HStack {
                        Text((folder as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button("Choose…", action: chooseFolder)
                    }
                }
                LabeledContent {
                    Text("AAC (.m4a) · 128 kbps")
                } label: {
                    Text("Format")
                    Text("YouTube's own audio, not re-encoded.")
                }
                Toggle("Save lyrics in the file", isOn: $savesLyrics)
                Toggle(isOn: $keepsPlaylists) {
                    Text("Keep downloaded playlists up to date")
                    Text("Songs added later download too.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = URL(filePath: folder, directoryHint: .isDirectory)
        panel.prompt = String(localized: "Choose")
        if panel.runModal() == .OK, let url = panel.url { folder = url.path(percentEncoded: false) }
    }
}
