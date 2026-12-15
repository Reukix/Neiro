import SwiftUI
import UIKit

/// Real-time 5-band DSP Equalizer (`60Hz – 14kHz`) & Playback Speed control sheet.
/// Changes apply live to `PlayerEngine` via `MTAudioProcessingTap` without interrupting playback.
struct EqualizerSheet: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(ThemeStore.self) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                // Playback Speed section
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(PlayerEngine.speedOptions, id: \.self) { speed in
                                let active = abs(player.playbackSpeed - speed) < 0.01
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    player.playbackSpeed = speed
                                } label: {
                                    Text(Self.formatSpeed(speed))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(active ? theme.onAccent : .primary)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(
                                            active ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.secondary.opacity(0.14)),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Playback Speed")
                }

                // Equalizer presets
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(EQPreset.allCases) { preset in
                                let active = player.eqPreset == preset
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    player.eqPreset = preset
                                } label: {
                                    Text(preset.displayName)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(active ? theme.onAccent : .primary)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(
                                            active ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.secondary.opacity(0.14)),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Equalizer Preset")
                }

                // 5-band live sliders
                Section {
                    ForEach(0..<5, id: \.self) { band in
                        let gain = player.eqGains.indices.contains(band) ? player.eqGains[band] : 0
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(EQPreset.labels[band])
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                Spacer()
                                Text(String(format: "%+.1f dB", gain))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(abs(gain) < 0.05 ? AnyShapeStyle(.secondary) : AnyShapeStyle(theme.accent))
                            }
                            Slider(
                                value: Binding(
                                    get: { player.eqGains.indices.contains(band) ? player.eqGains[band] : 0 },
                                    set: { player.setEQBand(band, gainDB: $0) }
                                ),
                                in: -12...12,
                                step: 0.5
                            )
                            .tint(theme.accent)
                        }
                        .padding(.vertical, 2)
                    }

                    if player.eqPreset != .flat {
                        Button("Reset Equalizer", role: .destructive) {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            player.eqPreset = .flat
                        }
                    }
                } header: {
                    Text("5-Band Equalizer")
                } footer: {
                    Text("EQ applies real-time 5-band biquad filtering directly to the audio stream. When active, streams switch to direct AAC or offline files for zero-latency processing.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Audio Effects")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    static func formatSpeed(_ speed: Float) -> String {
        if abs(speed - 1.0) < 0.01 { return "1×" }
        if abs(speed.rounded() - speed) < 0.01 { return "\(Int(speed.rounded()))×" }
        let hundredths = Int((speed * 100).rounded()) % 10
        return hundredths == 0 ? String(format: "%.1f×", speed) : String(format: "%.2f×", speed)
    }
}
