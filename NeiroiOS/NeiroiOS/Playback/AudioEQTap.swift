import AVFoundation
import CoreAudio
import Foundation
import MediaToolbox
import os

/// 5-band equalizer presets (60 Hz, 230 Hz, 910 Hz, 3.6 kHz, 14 kHz) in decibels (-12...+12 dB).
enum EQPreset: String, CaseIterable, Identifiable, Sendable {
    case flat
    case bassBoost
    case vocal
    case lateNight
    case acoustic
    case electronic
    case custom

    var id: String { rawValue }

    static let frequencies: [Double] = [60, 230, 910, 3600, 14000]
    static let labels: [String] = ["60Hz", "230Hz", "910Hz", "3.6k", "14k"]

    var displayName: String {
        switch self {
        case .flat: String(localized: "Off (Flat)")
        case .bassBoost: String(localized: "Bass Boost")
        case .vocal: String(localized: "Vocal Clarity")
        case .lateNight: String(localized: "Late Night")
        case .acoustic: String(localized: "Acoustic")
        case .electronic: String(localized: "Electronic")
        case .custom: String(localized: "Custom")
        }
    }

    var defaultGains: [Double] {
        switch self {
        case .flat:       [0, 0, 0, 0, 0]
        case .bassBoost:  [5.5, 3.0, 0.0, 0.5, 1.5]
        case .vocal:      [-1.5, 0.5, 3.8, 3.0, 1.0]
        case .lateNight:  [2.5, 1.0, -1.0, -2.5, -3.5]
        case .acoustic:   [2.0, 1.5, 0.5, 2.0, 2.5]
        case .electronic: [5.0, 2.0, -1.0, 2.5, 4.5]
        case .custom:     [0, 0, 0, 0, 0]
        }
    }
}

/// Lock-free real-time 5-band biquad DSP state shared safely between the main thread (UI sliders)
/// and CoreAudio's real-time audio render thread via `OSAllocatedUnfairLock`.
final class EQDSPState: Sendable {
    private struct Coefficients {
        var b0: Float = 1, b1: Float = 0, b2: Float = 0
        var a1: Float = 0, a2: Float = 0
    }

    private struct ChannelFilter {
        var z1: Float = 0
        var z2: Float = 0
    }

    private struct Storage {
        var gainsDB: [Double] = [0, 0, 0, 0, 0]
        var isActive: Bool = false
        var sampleRate: Double = 44100
        var coeffs: [Coefficients] = Array(repeating: Coefficients(), count: 5)
        // 2 channels × 5 bands
        var filters: [[ChannelFilter]] = Array(repeating: Array(repeating: ChannelFilter(), count: 5), count: 2)
    }

    private let lock = OSAllocatedUnfairLock(initialState: Storage())

    func setGains(_ gains: [Double]) {
        guard gains.count == 5 else { return }
        lock.withLock { storage in
            storage.gainsDB = gains.map { min(max($0, -12), 12) }
            storage.isActive = storage.gainsDB.contains { abs($0) > 0.05 }
            Self.recomputeCoefficients(&storage)
        }
    }

    func prepare(sampleRate: Double, channelCount: Int) {
        let rate = sampleRate > 8000 ? sampleRate : 44100
        let channels = max(1, min(channelCount, 8))
        lock.withLock { storage in
            storage.sampleRate = rate
            storage.filters = Array(repeating: Array(repeating: ChannelFilter(), count: 5), count: channels)
            Self.recomputeCoefficients(&storage)
        }
    }

    func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        guard frameCount > 0 else { return }
        lock.withLockUnchecked { storage in
            guard storage.isActive else { return }
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            let isNonInterleaved = buffers.count > 1

            if isNonInterleaved {
                for ch in 0..<min(buffers.count, storage.filters.count) {
                    guard let raw = buffers[ch].mData else { continue }
                    let samples = raw.assumingMemoryBound(to: Float.self)
                    Self.filterMono(samples: samples, count: frameCount, coeffs: storage.coeffs, state: &storage.filters[ch])
                }
            } else if let buf = buffers.first, let raw = buf.mData {
                let channels = max(1, Int(buf.mNumberChannels))
                let samples = raw.assumingMemoryBound(to: Float.self)
                if channels == 1 {
                    Self.filterMono(samples: samples, count: frameCount, coeffs: storage.coeffs, state: &storage.filters[0])
                } else {
                    Self.filterInterleaved(
                        samples: samples,
                        frameCount: frameCount,
                        stride: channels,
                        filteredChannels: min(channels, storage.filters.count),
                        coeffs: storage.coeffs,
                        states: &storage.filters
                    )
                }
            }
        }
    }

    private static func filterMono(
        samples: UnsafeMutablePointer<Float>,
        count: Int,
        coeffs: [Coefficients],
        state: inout [ChannelFilter]
    ) {
        for i in 0..<count {
            var x = samples[i]
            for b in 0..<5 {
                let c = coeffs[b]
                let y = c.b0 * x + state[b].z1
                let nextZ1 = c.b1 * x - c.a1 * y + state[b].z2
                let nextZ2 = c.b2 * x - c.a2 * y
                if y.isFinite && nextZ1.isFinite && nextZ2.isFinite {
                    state[b].z1 = nextZ1
                    state[b].z2 = nextZ2
                    x = y
                } else {
                    state[b].z1 = 0
                    state[b].z2 = 0
                }
            }
            samples[i] = max(-1.0, min(1.0, x))
        }
    }

    private static func filterInterleaved(
        samples: UnsafeMutablePointer<Float>,
        frameCount: Int,
        stride: Int,
        filteredChannels: Int,
        coeffs: [Coefficients],
        states: inout [[ChannelFilter]]
    ) {
        for f in 0..<frameCount {
            let base = f * stride
            for ch in 0..<filteredChannels {
                var x = samples[base + ch]
                for b in 0..<5 {
                    let c = coeffs[b]
                    let y = c.b0 * x + states[ch][b].z1
                    let nextZ1 = c.b1 * x - c.a1 * y + states[ch][b].z2
                    let nextZ2 = c.b2 * x - c.a2 * y
                    if y.isFinite && nextZ1.isFinite && nextZ2.isFinite {
                        states[ch][b].z1 = nextZ1
                        states[ch][b].z2 = nextZ2
                        x = y
                    } else {
                        states[ch][b].z1 = 0
                        states[ch][b].z2 = 0
                    }
                }
                samples[base + ch] = max(-1.0, min(1.0, x))
            }
        }
    }

    /// Standard Audio EQ Cookbook peaking / low-shelf / high-shelf biquad design.
    private static func recomputeCoefficients(_ storage: inout Storage) {
        let fs = storage.sampleRate
        let freqs = EQPreset.frequencies
        for b in 0..<5 {
            let db = storage.gainsDB[b]
            // Bypass near-flat gains or any band at/above Nyquist margin (prevents unstable poles on 22–24 kHz streams).
            if abs(db) < 0.05 || freqs[b] >= fs * 0.45 {
                storage.coeffs[b] = Coefficients()
                continue
            }
            let A = pow(10.0, db / 40.0)
            let w0 = 2.0 * .pi * freqs[b] / fs
            let cosW = cos(w0)
            let sinW = sin(w0)
            let q: Double = (b == 0 || b == 4) ? 0.707 : 1.15
            let alpha = sinW / (2.0 * q)

            let b0, b1, b2, a0, a1, a2: Double
            if b == 0 {
                // Low-shelf
                let twoSqrtAAlpha = 2.0 * sqrt(A) * alpha
                b0 = A * ((A + 1) - (A - 1) * cosW + twoSqrtAAlpha)
                b1 = 2 * A * ((A - 1) - (A + 1) * cosW)
                b2 = A * ((A + 1) - (A - 1) * cosW - twoSqrtAAlpha)
                a0 = (A + 1) + (A - 1) * cosW + twoSqrtAAlpha
                a1 = -2 * ((A - 1) + (A + 1) * cosW)
                a2 = (A + 1) + (A - 1) * cosW - twoSqrtAAlpha
            } else if b == 4 {
                // High-shelf
                let twoSqrtAAlpha = 2.0 * sqrt(A) * alpha
                b0 = A * ((A + 1) + (A - 1) * cosW + twoSqrtAAlpha)
                b1 = -2 * A * ((A - 1) + (A + 1) * cosW)
                b2 = A * ((A + 1) + (A - 1) * cosW - twoSqrtAAlpha)
                a0 = (A + 1) - (A - 1) * cosW + twoSqrtAAlpha
                a1 = 2 * ((A - 1) - (A + 1) * cosW)
                a2 = (A + 1) - (A - 1) * cosW - twoSqrtAAlpha
            } else {
                // Peaking EQ
                b0 = 1 + alpha * A
                b1 = -2 * cosW
                b2 = 1 - alpha * A
                a0 = 1 + alpha / A
                a1 = -2 * cosW
                a2 = 1 - alpha / A
            }

            storage.coeffs[b] = Coefficients(
                b0: Float(b0 / a0),
                b1: Float(b1 / a0),
                b2: Float(b2 / a0),
                a1: Float(a1 / a0),
                a2: Float(a2 / a0)
            )
        }
    }
}

/// Builds an `AVAudioMix` backed by `MTAudioProcessingTap` so real-time 5-band biquad EQ applies
/// live to direct MP4 and offline local `.m4a` `AVPlayerItem`s without touching `@MainActor`.
enum AudioEQTapBuilder {
    @MainActor
    static func makeAudioMix(for item: AVPlayerItem, dsp: EQDSPState) async -> AVAudioMix? {
        guard let tracks = try? await item.asset.loadTracks(withMediaType: .audio),
              let audioTrack = tracks.first else {
            return nil
        }
        return buildMix(for: audioTrack, dsp: dsp)
    }

    nonisolated private static func buildMix(for audioTrack: AVAssetTrack, dsp: EQDSPState) -> AVAudioMix? {
        let retainedBox = Unmanaged.passRetained(dsp).toOpaque()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: retainedBox,
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                let ptr = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<EQDSPState>.fromOpaque(ptr).release()
            },
            prepare: { tap, _, processingFormat in
                let dsp = Unmanaged<EQDSPState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let asbd = processingFormat.pointee
                dsp.prepare(sampleRate: asbd.mSampleRate, channelCount: Int(asbd.mChannelsPerFrame))
            },
            unprepare: nil,
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap,
                    numberFrames,
                    bufferListInOut,
                    flagsOut,
                    nil,
                    numberFramesOut
                )
                guard status == noErr else { return }
                let dsp = Unmanaged<EQDSPState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                dsp.process(bufferList: bufferListInOut, frameCount: Int(numberFramesOut.pointee))
            }
        )

        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tap
        )
        guard status == noErr, let createdTap = tap else {
            Unmanaged<EQDSPState>.fromOpaque(retainedBox).release()
            return nil
        }

        let inputParams = AVMutableAudioMixInputParameters(track: audioTrack)
        inputParams.audioTapProcessor = createdTap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [inputParams]
        return mix
    }
}
