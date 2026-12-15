import SwiftUI

/// Autoplay's switch, at the foot of Up Next, as in the design.
struct AutoplayToggle: View {
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Autoplay").fontWeight(.medium)
                Text("Similar music when the queue ends").font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)   // the switch says it, with the hint
            Spacer()
            Toggle("Autoplay", isOn: $player.autoplay)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .accessibilityHint("Similar music when the queue ends")
        }
        .padding(EdgeInsets(top: 10, leading: 6, bottom: 0, trailing: 6))
        .overlay(alignment: .top) { Divider() }
    }
}
