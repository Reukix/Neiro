import SwiftUI

/// The floating bar's volume: a speaker filling with it, and a short slider beside it.
struct InlineVolume: View {
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player
        HStack(spacing: 6) {
            Image(systemName: "speaker.wave.3.fill", variableValue: Double(player.volume))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Slider(value: $player.volume, in: 0...1) { Text("Volume") }
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 84)
        }
    }
}
