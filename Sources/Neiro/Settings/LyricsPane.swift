import SwiftUI
import YTMKit

/// Settings › Lyrics: where lyrics come from, whether translations show, text size, and local cache.
struct LyricsPane: View {
    @Environment(SongExtras.self) private var extras
    @AppStorage("lyricsSource") private var source = LyricsPreference.automatic
    @AppStorage("lyricsTextSize") private var textSize = LyricsTextSize.medium
    @AppStorage("showLyricsTranslation") private var showsTranslation = true
    @AppStorage(MenuBarDisplayMode.prefersTranslationKey) private var menuBarPrefersTranslation = false
    @State private var cacheCleared = false

    var body: some View {
        Form {
            Section {
                Picker(selection: $source) {
                    ForEach(LyricsPreference.allCases, id: \.self) { option in
                        Text(option.localizedTitle).tag(option)
                    }
                } label: {
                    Text("Source")
                    Text("Tries each source in turn and uses the first with synced lyrics.")
                }
                Toggle(isOn: $showsTranslation) {
                    Text("Show lyric translations")
                    Text("Shows translated lines underneath and prefers bilingual lyrics in Automatic mode.")
                }
                Toggle(isOn: $menuBarPrefersTranslation) {
                    Text("Prefer translation in menu bar")
                    Text("Shows translated lyrics in the top menu bar when available.")
                }
                Picker("Text size", selection: $textSize) {
                    Text("Small").tag(LyricsTextSize.small)
                    Text("Medium").tag(LyricsTextSize.medium)
                    Text("Large").tag(LyricsTextSize.large)
                }
                .pickerStyle(.segmented)
            }
            Section {
                LabeledContent {
                    HStack(spacing: 8) {
                        if cacheCleared {
                            Text("Cleared")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Button("Clear Cache") {
                            Task {
                                await extras.clearLyricsCache()
                                cacheCleared = true
                            }
                        }
                    }
                } label: {
                    Text("Lyrics cache")
                    Text("Cached lyrics load instantly when replaying songs.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

extension LyricsPreference {
    var localizedTitle: LocalizedStringKey {
        switch self {
        case .automatic: "Automatic"
        case .netease: "NetEase Cloud Music"
        case .qqMusic: "QQ Music"
        case .lrclib: "LRCLib"
        case .youTubeMusic: "YouTube Music"
        }
    }
}
