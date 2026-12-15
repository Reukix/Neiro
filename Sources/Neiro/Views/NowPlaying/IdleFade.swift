import AppKit
import SwiftUI

extension EnvironmentValues {
    /// Now Playing's controls faded out: full screen, the pointer resting (IdleFade).
    @Entry var controlsFaded = false
}

/// Full-screen Now Playing: once the pointer rests 3 s, its controls fade and the pointer hides,
/// leaving the artwork, the song and the panel; moving it, or a key, brings them back. Never with
/// VoiceOver or Switch Control on.
struct IdleFade: ViewModifier {
    let isOn: Bool
    @State private var moves = 0
    @State private var resting = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl

    func body(content: Content) -> some View {
        content
            .environment(\.controlsFaded, isOn && resting && !voiceOver && !switchControl)
            .onContinuousHover { _ in wake() }
            .onKeyPress { _ in
                wake()
                return .ignored
            }
            .onChange(of: isOn) {
                resting = false
                moves &+= 1
            }
            .task(id: moves) {
                guard isOn else { return }
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                resting = true
                NSCursor.setHiddenUntilMouseMoves(true)
            }
    }

    private func wake() {
        guard isOn else { return }
        if resting { resting = false }
        moves &+= 1
    }
}

extension View {
    /// Fades out while full-screen Now Playing's pointer rests (IdleFade).
    func fadesWhenIdle() -> some View { modifier(FadesWhenIdle()) }
}

private struct FadesWhenIdle: ViewModifier {
    @Environment(\.controlsFaded) private var faded

    func body(content: Content) -> some View {
        content
            .opacity(faded ? 0 : 1)
            .allowsHitTesting(!faded)
            .animation(.easeInOut(duration: 0.6), value: faded)
    }
}
