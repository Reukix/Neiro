import SwiftUI
import YTMKit

/// Quick switchers in the menu bar popover for what appears beside the listening cat icon
/// and which lyrics source is preferred.
struct MenuBarDisplayMenu: View {
    @AppStorage(MenuBarDisplayMode.key) private var mode = MenuBarDisplayMode.current()
    @AppStorage(MenuBarDisplayMode.prefersTranslationKey) private var prefersTranslation = false

    var body: some View {
        Menu {
            Picker("Menu bar display", selection: $mode) {
                ForEach(MenuBarDisplayMode.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Toggle("Prefer translation in menu bar", isOn: $prefersTranslation)
                .disabled(mode != .lyrics)
        } label: {
            MenuRowLabel(title: "Menu bar display") {
                Text(mode.title)
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).accessibilityHidden(true)
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
    }
}

struct MenuBarLyricsSourceMenu: View {
    @AppStorage("lyricsSource") private var source = LyricsPreference.automatic

    var body: some View {
        Menu {
            Picker("Lyrics source", selection: $source) {
                ForEach(LyricsPreference.allCases, id: \.self) { option in
                    Text(option.localizedTitle).tag(option)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            MenuRowLabel(title: "Lyrics source") {
                Text(source.localizedTitle)
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).accessibilityHidden(true)
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
    }
}
