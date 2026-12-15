import SwiftUI

/// Settings › Discord: whether the user's Discord profile shows the song (Rich Presence).
/// `DiscordPresence` follows the same default.
struct DiscordSettingsSection: View {
    @AppStorage("discordPresence") private var showsPresence = false

    var body: some View {
        Section("Discord") {
            Toggle(isOn: $showsPresence) {
                Text("Show what you're playing on Discord")
                Text("Your Discord profile shows the song while Neiro plays it.")
            }
        }
    }
}
