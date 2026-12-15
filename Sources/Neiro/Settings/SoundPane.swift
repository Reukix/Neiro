import SwiftUI

/// Settings › Sound: where the music plays, and what's done to it on the way.
struct SoundPane: View {
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player
        Form {
            Section("Output") {
                LabeledContent("Plays through") {
                    Text("System output · AirPlay from the player")
                }
            }
            Section("Sound") {
                Toggle(isOn: $player.sound.matchesLoudness) {
                    Text("Match loudness")
                    Text("Every song at the same perceived volume, so fades have no jumps.")
                }
                Picker(selection: $player.sound.speed) {
                    Text("0.75×").tag(Float(0.75))
                    Text("1×").tag(Float(1))
                    Text("1.25×").tag(Float(1.25))
                    Text("1.5×").tag(Float(1.5))
                } label: {
                    Text("Playback speed")
                    Text("Pitch stays the same.")
                }
            }
        }
        .formStyle(.grouped)
    }
}
