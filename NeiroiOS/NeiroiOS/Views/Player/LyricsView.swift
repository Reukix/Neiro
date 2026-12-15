import SwiftUI
import YTMKit

/// Synced bilingual lyrics view with auto-scroll, tap-to-seek, manual scroll pause with auto-resume,
/// source switcher (Automatic / NetEase / QQ Music / LRCLib / YouTube Music), and ±0.5s timing offset.
struct LyricsView: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(LyricsStore.self) private var lyrics
    @Environment(ThemeStore.self) private var theme

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if lyrics.isLoading {
                    ProgressView()
                        .tint(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let loaded = lyrics.lyrics, loaded.isSynced {
                    SyncedLyricsScrollView(
                        lyrics: loaded,
                        currentIndex: loaded.line(at: player.position + lyrics.offset),
                        offset: lyrics.offset,
                        showTranslation: lyrics.showTranslation
                    )
                    .id(lyrics.videoID)
                } else if let loaded = lyrics.lyrics {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(Array(loaded.lines.enumerated()), id: \.offset) { _, line in
                                Text(line.text)
                                    .font(.title3.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.9))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 20)
                    }
                } else if let err = lyrics.errorMessage {
                    ContentUnavailableView("Couldn't Load Lyrics", systemImage: "wifi.exclamationmark", description: Text(err))
                } else {
                    ContentUnavailableView("No Lyrics Available", systemImage: "quote.bubble")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            lyricsControlStrip
        }
        .task(id: "\(player.current?.videoID ?? "")|\(lyrics.preference.rawValue)|\(lyrics.showTranslation)") {
            await lyrics.load(for: player.current, liveDuration: player.duration)
        }
    }

    private var lyricsControlStrip: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(LyricsPreference.allCases, id: \.self) { option in
                    Button {
                        lyrics.preference = option
                    } label: {
                        if lyrics.preference == option {
                            Label(option.displayName, systemImage: "checkmark")
                        } else {
                            Text(option.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(lyrics.lyrics?.source ?? lyrics.preference.displayName)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.white.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)

            Button {
                lyrics.showTranslation.toggle()
            } label: {
                Text("译")
                    .font(.caption.bold())
                    .foregroundStyle(lyrics.showTranslation ? theme.onAccent : .white.opacity(0.8))
                    .frame(width: 28, height: 28)
                    .background(lyrics.showTranslation ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.white.opacity(0.12)),
                                in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Toggle Translation")

            Spacer()

            if lyrics.lyrics?.isSynced == true {
                HStack(spacing: 6) {
                    Button {
                        lyrics.adjustOffset(by: -LyricsOffsetStore.step)
                    } label: {
                        Image(systemName: "minus")
                            .font(.caption.bold())
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)

                    Button {
                        lyrics.resetOffset()
                    } label: {
                        Text(LyricsOffsetStore.formatted(lyrics.offset))
                            .font(.caption.monospacedDigit().weight(lyrics.offset == 0 ? .regular : .semibold))
                            .foregroundStyle(lyrics.offset == 0 ? .white.opacity(0.75) : theme.accent)
                            .frame(minWidth: 42)
                    }
                    .buttonStyle(.plain)
                    .disabled(lyrics.offset == 0)

                    Button {
                        lyrics.adjustOffset(by: LyricsOffsetStore.step)
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption.bold())
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.white.opacity(0.12), in: Capsule())
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
    }
}

private struct SyncedLyricsScrollView: View {
    let lyrics: Lyrics
    let currentIndex: Int?
    let offset: Double
    let showTranslation: Bool

    @Environment(PlayerEngine.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var scrollPosition = ScrollPosition(idType: Int.self)
    @State private var userBrowsing = false
    @State private var resumeTask: Task<Void, Never>?

    var body: some View {
        let focus = currentIndex ?? 0
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Color.clear.frame(height: 110)

                ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { idx, line in
                    let active = idx == currentIndex
                    let distance = min(abs(idx - focus), 4)
                    Button {
                        if let start = line.start {
                            resumeNow()
                            player.seek(to: max(0, start - offset))
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(line.text)
                                .font(.system(size: active ? 24 : 20, weight: active ? .bold : .semibold))
                                .foregroundStyle(.white)
                            if showTranslation, let trans = line.translation, !trans.isEmpty {
                                Text(trans)
                                    .font(.system(size: active ? 16 : 14, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.82))
                            }
                        }
                        .opacity(active ? 1.0 : max(0.28, 0.72 - Double(distance) * 0.13))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: line.text.isEmpty ? 10 : nil)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .id(idx)
                }

                Color.clear.frame(height: 140)
            }
            .scrollTargetLayout()
            .padding(.horizontal, 24)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: currentIndex)
        }
        .scrollIndicators(.hidden)
        .scrollPosition($scrollPosition, anchor: .center)
        .onScrollPhaseChange { _, phase in
            switch phase {
            case .interacting, .tracking:
                resumeTask?.cancel()
                resumeTask = nil
                userBrowsing = true
            case .decelerating:
                if userBrowsing {
                    resumeTask?.cancel()
                    resumeTask = nil
                }
            case .idle:
                guard userBrowsing else { return }
                resumeTask?.cancel()
                resumeTask = Task {
                    try? await Task.sleep(for: .milliseconds(3500))
                    guard !Task.isCancelled else { return }
                    userBrowsing = false
                    follow(animated: true)
                }
            case .animating:
                break
            }
        }
        .onChange(of: currentIndex, initial: true) { old, new in
            guard !userBrowsing || old == new else { return }
            follow(animated: old != new)
        }
        .onDisappear {
            resumeTask?.cancel()
            resumeTask = nil
        }
    }

    private func resumeNow() {
        resumeTask?.cancel()
        resumeTask = nil
        userBrowsing = false
    }

    private func follow(animated: Bool) {
        withAnimation(animated && !reduceMotion ? .smooth(duration: 0.45) : nil) {
            scrollPosition.scrollTo(id: currentIndex ?? 0, anchor: .center)
        }
    }
}
