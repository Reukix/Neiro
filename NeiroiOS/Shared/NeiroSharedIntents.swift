import AppIntents
import Foundation

/// Interactive playback intents shared by Siri, Shortcuts, Control Center, and Live Activities.
/// Conforming to `AudioPlaybackIntent` ensures iOS routes execution directly into the main app process
/// even when triggered from the Dynamic Island, Lock Screen, or Control Center widget.
struct NeiroTogglePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause Neiro"
    static let description = IntentDescription("Toggles music playback in Neiro.")

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        NeiroRuntimeBridge.shared.player?.togglePlayPause()
        #endif
        return .result()
    }
}

struct NeiroNextTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next Song in Neiro"
    static let description = IntentDescription("Skips to the next song in Neiro.")

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        NeiroRuntimeBridge.shared.player?.next()
        #endif
        return .result()
    }
}

struct NeiroPreviousTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous Song in Neiro"
    static let description = IntentDescription("Returns to the previous song in Neiro.")

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        NeiroRuntimeBridge.shared.player?.previous()
        #endif
        return .result()
    }
}

struct NeiroOpenAppIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Neiro"
    static let description = IntentDescription("Opens Neiro to Now Playing.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        if NeiroRuntimeBridge.shared.player?.current != nil {
            NeiroRuntimeBridge.shared.coordinator?.showNowPlaying = true
        }
        #endif
        return .result()
    }
}
