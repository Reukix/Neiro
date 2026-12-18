import SwiftUI

/// Shuffle, Previous, Play or Pause, Next, Repeat, plus a compact volume bar right underneath.
struct MenuBarTransport: View {
    @Environment(Player.self) private var player
    @State private var volumeBeforeMute: Float = 1

    var body: some View {
        @Bindable var player = player
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button("Shuffle", systemImage: "shuffle") { player.isShuffled.toggle() }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(player.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .buttonStyle(GlyphButtonStyle(size: 28))
                    .accessibilityAddTraits(player.isShuffled ? .isSelected : [])
                Spacer(minLength: 0)
                Button("Previous", systemImage: "backward.fill", action: player.previous)
                    .font(.system(size: 15))
                    .buttonStyle(GlyphButtonStyle(size: 32))
                Button(player.isPlaying ? "Pause" : "Play",
                       systemImage: player.isPlaying ? "pause.fill" : "play.fill",
                       action: player.togglePlay)
                    .font(.system(size: 22))
                    .contentTransition(.symbolEffect(.replace))
                    .buttonStyle(GlyphButtonStyle(size: 38))
                Button("Next", systemImage: "forward.fill", action: player.next)
                    .font(.system(size: 15))
                    .buttonStyle(GlyphButtonStyle(size: 32))
                Spacer(minLength: 0)
                Button(player.repeatMode.label, systemImage: player.repeatMode.symbol) {
                    player.repeatMode = player.repeatMode.next
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(player.repeatMode.isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
                .buttonStyle(GlyphButtonStyle(size: 28))
                .help(player.repeatMode.label)
                .accessibilityAddTraits(player.repeatMode.isActive ? .isSelected : [])
            }
            .labelStyle(.iconOnly)
            .disabled(player.current == nil)

            HStack(spacing: 8) {
                Button(player.volume > 0 ? "Mute" : "Unmute", systemImage: speakerIcon, action: toggleMute)
                    .labelStyle(.iconOnly)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                    .frame(width: 18)
                Slider(value: $player.volume, in: 0...1) { Text("Volume") }
                    .labelsHidden()
                    .controlSize(.mini)
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 4)
        }
    }

    private var speakerIcon: String {
        if player.volume <= 0.001 { return "speaker.slash.fill" }
        if player.volume < 0.35 { return "speaker.wave.1.fill" }
        if player.volume < 0.7 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func toggleMute() {
        if player.volume > 0.001 {
            volumeBeforeMute = player.volume
            player.volume = 0
        } else {
            player.volume = max(0.2, volumeBeforeMute)
        }
    }
}
