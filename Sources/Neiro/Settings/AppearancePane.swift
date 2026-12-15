import SwiftUI

struct AppearancePane: View {
    @AppStorage("playerStyle") private var style = PlayerStyle.toolbar
    @AppStorage("appearance") private var appearance = AppearanceMode.automatic
    @AppStorage("accent") private var accent = AccentChoice.gold
    @AppStorage("liquidGlass") private var liquidGlass = true
    @AppStorage("livingArtwork") private var livingArtwork = true

    var body: some View {
        Form {
            Section("Theme") {
                LabeledContent("Style") {
                    HStack(spacing: 14) {
                        ForEach(PlayerStyle.allCases) { option in
                            StyleTile(style: option, isSelected: style == option) { style = option }
                        }
                    }
                    .accessibilityRepresentation {
                        Picker("Style", selection: $style) {
                            ForEach(PlayerStyle.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.radioGroup)
                    }
                }
                Picker("Appearance", selection: $appearance) {
                    Text("Automatic").tag(AppearanceMode.automatic)
                    Text("Light").tag(AppearanceMode.light)
                    Text("Dark").tag(AppearanceMode.dark)
                }
                // Here too, not only in the main window: with it closed, Settings and the mini player still follow.
                .onChange(of: appearance) { NSApp.appearance = appearance.nsAppearance }
                LabeledContent {
                    AccentSwatches(selection: $accent)
                } label: {
                    Text("Accent color")
                    Text("System follows your Mac. With Multicolor, Neiro uses its own Moon Gold.")
                }
            }
            Section {
                Toggle(isOn: $liquidGlass) {
                    Text("Liquid Glass")
                    Text("""
                        Translucent sidebar, toolbar, player and panels that pick up the artwork behind them. \
                        Off: solid surfaces.
                        """)
                }
                Toggle(isOn: $livingArtwork) {
                    Text("Living artwork")
                    Text("The album art drifts behind Now Playing. Off: a still blur.")
                }
            } header: {
                Text("Materials")
            } footer: {
                Text("""
                    Neiro also follows Reduce Transparency and Reduce Motion in \
                    System Settings › Accessibility › Display.
                    """)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
