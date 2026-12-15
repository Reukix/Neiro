import SwiftUI

/// Crossfade's length, or Off, from the menu bar panel: the same setting as Settings › Playback.
struct CrossfadeMenu: View {
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player
        let settings = player.settings
        // The usual lengths, and whatever Settings' slider was left on.
        let lengths = Set([2, 4, 6, 8, 12, Int(settings.length)]).sorted()
        Menu {
            Picker("Crossfade", selection: $player.settings.lengthOrOff) {
                Text("Off").tag(0.0)
                ForEach(lengths, id: \.self) { Text("\($0) s").tag(Double($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            MenuRowLabel(title: "Crossfade") {
                Text(settings.enabled ? "\(Int(settings.length)) s" : "Off")
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).accessibilityHidden(true)
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
    }
}
