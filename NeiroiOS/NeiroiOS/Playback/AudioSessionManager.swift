import AVFoundation
import Foundation

/// Manages iOS `AVAudioSession` for background playback, AirPlay 2 (`longFormAudio`), phone/Siri
/// interruptions, and audio route changes without breaking playback when switching AirPlay devices.
@MainActor
final class AudioSessionManager {
    nonisolated(unsafe) private var interruptionObserver: NSObjectProtocol?
    nonisolated(unsafe) private var routeObserver: NSObjectProtocol?
    nonisolated(unsafe) private var resetObserver: NSObjectProtocol?
    private var wasPlayingBeforeInterruption = false

    deinit {
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        if let resetObserver { NotificationCenter.default.removeObserver(resetObserver) }
    }

    func configure(
        isPlaying: @escaping @MainActor () -> Bool,
        pause: @escaping @MainActor () -> Void,
        resume: @escaping @MainActor () -> Void,
        onRouteChanged: @escaping @MainActor () -> Void
    ) {
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        if let resetObserver { NotificationCenter.default.removeObserver(resetObserver) }
        activate(forceCategory: true)

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let typeRaw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            MainActor.assumeIsolated {
                guard let self, let typeRaw,
                      let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
                switch type {
                case .began:
                    if isPlaying() {
                        self.wasPlayingBeforeInterruption = true
                        pause()
                    }
                case .ended:
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                    if self.wasPlayingBeforeInterruption && options.contains(.shouldResume) {
                        self.activate()
                        resume()
                    }
                    self.wasPlayingBeforeInterruption = false
                @unknown default:
                    break
                }
            }
        }

        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let reasonRaw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let previousRoute = notification.userInfo?[AVAudioSessionRouteChangePreviousRouteKey]
                as? AVAudioSessionRouteDescription
            let previousPorts = previousRoute?.outputs.map(\.portType) ?? []
            MainActor.assumeIsolated {
                guard let self, let reasonRaw,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
                switch reason {
                case .oldDeviceUnavailable:
                    // Pause only when headphones/Bluetooth disconnect and fall back to the built-in speaker.
                    let currentPorts = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
                    let fellBackToSpeaker = currentPorts.contains(.builtInSpeaker)
                    let headphonePorts: Set<AVAudioSession.Port> = [
                        .headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio,
                    ]
                    if fellBackToSpeaker && previousPorts.contains(where: { headphonePorts.contains($0) }) {
                        pause()
                    } else {
                        onRouteChanged()
                    }
                case .newDeviceAvailable, .override, .routeConfigurationChange:
                    // Do not call setCategory mid-transition, which can disrupt AirPlay 2 handshakes.
                    onRouteChanged()
                case .categoryChange:
                    if isPlaying() && AVAudioSession.sharedInstance().category != .playback {
                        self.activate(forceCategory: true)
                    }
                    onRouteChanged()
                default:
                    break
                }
            }
        }

        resetObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.activate(forceCategory: true)
                onRouteChanged()
            }
        }
    }

    /// Configures `.playback` with Apple's AirPlay 2 `.longFormAudio` policy (note: `.allowAirPlay` and
    /// `.allowBluetoothA2DP` are invalid on `.playback` and would fail with `Error -50`).
    func activate(forceCategory: Bool = false) {
        let session = AVAudioSession.sharedInstance()
        if forceCategory || session.category != .playback || session.routeSharingPolicy != .longFormAudio {
            do {
                try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
            } catch {
                try? session.setCategory(.playback, mode: .default)
            }
        }
        try? session.setActive(true)
    }
}
