import AppIntents
import SwiftUI
import WidgetKit

/// iOS 18+ Control Center & Lock Screen quick button to Play / Pause Neiro.
struct NeiroPlayPauseControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dev.neiro.ios.control.playpause") {
            ControlWidgetButton(action: NeiroTogglePlaybackIntent()) {
                Label("Play / Pause", systemImage: "playpause.fill")
            }
        }
        .displayName("Neiro Play / Pause")
        .description("Toggle music playback in Neiro from Control Center.")
    }
}

/// iOS 18+ Control Center & Action Button shortcut to open Neiro directly to Now Playing.
struct NeiroOpenAppControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dev.neiro.ios.control.open") {
            ControlWidgetButton(action: NeiroOpenAppIntent()) {
                Label("Neiro", systemImage: "music.note")
            }
        }
        .displayName("Open Neiro")
        .description("Launch Neiro straight to Now Playing.")
    }
}
