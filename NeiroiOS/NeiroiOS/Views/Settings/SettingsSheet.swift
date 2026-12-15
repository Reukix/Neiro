import SwiftUI
import YTMKit

struct SettingsSheet: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlayerEngine.self) private var player
    @Environment(LyricsStore.self) private var lyrics
    @Environment(DownloadStore.self) private var downloads
    @Environment(ThemeStore.self) private var theme
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss

    @State private var clearedNotice = false
    @State private var clearedArtworkNotice = false
    @State private var showEqualizer = false
    @State private var showOpenLinkAlert = false
    @State private var linkInput = ""
    @State private var linkStatusMessage: String?

    private let selectablePresets: [ThemePreset] = [
        .appleRed, .moonGold, .coralOrange, .oceanBlue, .irisPurple, .emeraldGreen, .sakuraPink,
    ]

    var body: some View {
        @Bindable var player = player
        @Bindable var lyrics = lyrics
        @Bindable var theme = theme
        @Bindable var coordinator = coordinator

        NavigationStack {
            Form {
                Section("Account") {
                    if account.isSignedIn {
                        HStack(spacing: 12) {
                            ArtworkView(url: account.info?.photo, isCircular: true)
                                .frame(width: 46, height: 46)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.info?.name ?? "YouTube Music")
                                    .font(.headline)
                                if let handle = account.info?.handle {
                                    Text(handle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if account.info?.isPremium == true {
                                Text("Premium")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(theme.accent.opacity(0.18), in: Capsule())
                                    .foregroundStyle(theme.accent)
                            }
                        }

                        if !account.channels.isEmpty {
                            Picker("Channel", selection: Binding(
                                get: { account.activePageID ?? "" },
                                set: { newVal in
                                    Task { await account.switchChannel(pageID: newVal.isEmpty ? nil : newVal) }
                                }
                            )) {
                                Text("Personal Account").tag("")
                                ForEach(account.channels, id: \.pageID) { channel in
                                    Text(channel.name).tag(channel.pageID)
                                }
                            }
                        }

                        Button("Sign Out", role: .destructive) {
                            Task { await account.signOut() }
                        }
                    } else {
                        Button {
                            dismiss()
                            coordinator.showSignIn = true
                        } label: {
                            Label("Sign in to YouTube Music", systemImage: "person.crop.circle.badge.plus")
                        }
                    }
                }

                Section("Appearance") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Accent Color")
                            Spacer()
                            Text(theme.preset.displayName)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(selectablePresets) { preset in
                                    let selected = theme.preset == preset
                                    Button {
                                        theme.preset = preset
                                    } label: {
                                        ZStack {
                                            Circle()
                                                .fill(preset.swatchColor)
                                                .frame(width: 30, height: 30)
                                            if selected {
                                                Circle()
                                                    .strokeBorder(preset.swatchColor, lineWidth: 2)
                                                    .frame(width: 38, height: 38)
                                                Image(systemName: "checkmark")
                                                    .font(.caption.bold())
                                                    .foregroundStyle(preset == .moonGold ? .black : .white)
                                            }
                                        }
                                        .frame(width: 40, height: 40)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(preset.displayName)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    ColorPicker("Custom Color", selection: $theme.customColor, supportsOpacity: false)

                    Toggle("Unfolded Side Lyrics Panel", isOn: $coordinator.showDuoSidePanel)
                }

                Section("Lyrics") {
                    Picker("Lyrics Source", selection: $lyrics.preference) {
                        ForEach(LyricsPreference.allCases, id: \.self) { pref in
                            Text(pref.displayName).tag(pref)
                        }
                    }

                    Toggle("Show Chinese Translations", isOn: $lyrics.showTranslation)

                    Toggle("Live Lyrics in Dynamic Island", isOn: $lyrics.showLiveLyricsInNowPlaying)

                    if lyrics.showLiveLyricsInNowPlaying {
                        Toggle("Prefer Translation in Dynamic Island", isOn: $lyrics.preferTranslationInNowPlaying)
                    }

                    if player.current != nil {
                        HStack(spacing: 10) {
                            Text("Lyrics Timing Offset")
                            Spacer()
                            Button {
                                lyrics.adjustOffset(by: -LyricsOffsetStore.step)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .font(.title3)
                            }
                            .buttonStyle(.plain)

                            Button {
                                lyrics.resetOffset()
                            } label: {
                                Text(LyricsOffsetStore.formatted(lyrics.offset))
                                    .font(.subheadline.monospacedDigit().weight(lyrics.offset == 0 ? .regular : .semibold))
                                    .foregroundStyle(lyrics.offset == 0 ? .secondary : theme.accent)
                                    .frame(minWidth: 48)
                            }
                            .buttonStyle(.plain)
                            .disabled(lyrics.offset == 0)

                            Button {
                                lyrics.adjustOffset(by: LyricsOffsetStore.step)
                            } label: {
                                Image(systemName: "plus.circle")
                                    .font(.title3)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        Task {
                            await lyrics.clearCache(reloading: player.current, liveDuration: player.duration)
                            clearedNotice = true
                        }
                    } label: {
                        HStack {
                            Text("Clear Lyrics Cache")
                            Spacer()
                            if clearedNotice {
                                Text("Cleared")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    Picker("Audio Quality", selection: $player.audioQuality) {
                        ForEach(AudioQuality.allCases, id: \.self) { tier in
                            Text(tier.displayName).tag(tier)
                        }
                    }

                    Picker("Playback Speed", selection: $player.playbackSpeed) {
                        ForEach(PlayerEngine.speedOptions, id: \.self) { speed in
                            Text(EqualizerSheet.formatSpeed(speed)).tag(speed)
                        }
                    }

                    Button {
                        showEqualizer = true
                    } label: {
                        HStack {
                            Text("Equalizer")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(player.eqPreset.displayName)
                                .foregroundStyle(player.isEQActive ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.secondary))
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Crossfade")
                            Spacer()
                            Text(player.crossfadeSeconds < 0.5 ? "Off" : String(format: "%.0f s", player.crossfadeSeconds))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $player.crossfadeSeconds, in: 0...12, step: 1)
                    }

                    Toggle("Loudness Normalization", isOn: $player.normalizeLoudness)
                    Toggle("Autoplay Similar Songs", isOn: $player.autoplayEnabled)
                } header: {
                    Text("Playback")
                } footer: {
                    Text(player.audioQuality.detailDescription)
                }

                Section("Storage & Links") {
                    LabeledContent("Offline Downloads") {
                        Text(downloads.downloads.isEmpty ? "0" : "\(downloads.downloads.count) · \(downloads.formattedTotalSize)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    Button {
                        Task {
                            await ArtworkImageCache.shared.clearDiskCache()
                            clearedArtworkNotice = true
                        }
                    } label: {
                        HStack {
                            Text("Clear Artwork Cache")
                            Spacer()
                            if clearedArtworkNotice {
                                Text("Cleared")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Button {
                        linkInput = UIPasteboard.general.string ?? ""
                        showOpenLinkAlert = true
                    } label: {
                        Label("Open YouTube / YTM Link", systemImage: "link")
                    }

                    if let linkStatusMessage {
                        Text(linkStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("About") {
                    LabeledContent("App", value: "Neiro for iOS")
                    LabeledContent("Engine", value: "YTMKit (Swift 6)")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showEqualizer) {
                EqualizerSheet()
                    .environment(player)
                    .environment(theme)
                    .tint(theme.accent)
            }
            .alert("Open YouTube / YTM Link", isPresented: $showOpenLinkAlert) {
                TextField("https://music.youtube.com/...", text: $linkInput)
                Button("Cancel", role: .cancel) {}
                Button("Open") {
                    let raw = linkInput
                    Task {
                        do {
                            let ok = try await NeiroLinkHandler.openText(raw, ytm: player.ytm, player: player, coordinator: coordinator)
                            if ok {
                                dismiss()
                            } else {
                                linkStatusMessage = String(localized: "Unrecognized YouTube link.")
                            }
                        } catch {
                            linkStatusMessage = error.localizedDescription
                        }
                    }
                }
            }
        }
    }
}
