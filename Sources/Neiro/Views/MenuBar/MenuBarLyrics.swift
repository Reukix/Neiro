import SwiftUI
import YTMKit

/// Compact lyrics view for the menu bar popover, adapting to both light and dark system appearances.
/// Synced lyrics auto-scroll to the active line, seek on click, and include quick timing offset controls.
struct MenuBarLyrics: View {
    @Environment(Player.self) private var player
    @Environment(SongExtras.self) private var extras
    @AppStorage("lyricsSource") private var source = LyricsPreference.automatic
    @AppStorage("showLyricsTranslation") private var showsTranslation = true
    @AppStorage(MenuBarDisplayMode.prefersTranslationKey) private var menuBarPrefersTranslation = false

    var body: some View {
        let videoID = player.current?.videoID
        let offset = extras.lyricsOffset(for: videoID)
        let loadKey = "\(videoID ?? "")|\(source.rawValue)|\(showsTranslation || menuBarPrefersTranslation)"
        Group {
            switch extras.lyrics(for: videoID) {
            case .success(let lyrics?)? where lyrics.isSynced:
                MenuBarSyncedLyrics(
                    lyrics: lyrics,
                    current: lyrics.line(at: player.position + offset),
                    videoID: videoID,
                    offset: offset
                )
                .id(videoID)
            case .success(let lyrics?)?:
                MenuBarPlainLyrics(lyrics: lyrics)
            case .failure(let error)?:
                empty(title: "Couldn't load the lyrics", detail: error.localizedDescription)
            case nil where videoID != nil:
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            default:
                empty(
                    title: videoID == nil ? "Nothing playing" : "No lyrics for this song",
                    detail: videoID == nil ? "Play something in Neiro" : nil
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: loadKey) {
            await extras.loadLyrics(
                for: player.current,
                preferring: source,
                preferTranslation: showsTranslation || menuBarPrefersTranslation
            )
        }
    }

    private func empty(title: LocalizedStringKey, detail: String?) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            if let detail {
                Text(LocalizedStringKey(detail))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct MenuBarSyncedLyrics: View {
    let lyrics: Lyrics
    let current: Int?
    let videoID: String?
    let offset: Double
    @Environment(Player.self) private var player
    @Environment(SongExtras.self) private var extras
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("showLyricsTranslation") private var showsTranslation = true
    @State private var position = ScrollPosition(idType: Int.self)
    @State private var userBrowsing = false
    @State private var resumeFollowTask: Task<Void, Never>?

    var body: some View {
        let focus = current ?? 0
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Color.clear.frame(height: 44)
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                        let active = index == current
                        let distance = min(abs(index - focus), 4)
                        Button {
                            if let start = line.start {
                                resumeFollowingNow()
                                player.seek(to: max(0, start - offset))
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.text)
                                    .font(.system(size: active ? 14 : 13, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                                if showsTranslation, let translation = line.translation, !translation.isEmpty {
                                    Text(translation)
                                        .font(.system(size: active ? 11.5 : 11))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .opacity(active ? 1 : max(0.35, 0.78 - Double(distance) * 0.14))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: line.text.isEmpty ? 6 : nil)
                            .padding(.horizontal, 8)
                            .padding(.vertical, line.text.isEmpty ? 0 : 4)
                            .background(active && !line.text.isEmpty ? AnyShapeStyle(.tint.opacity(0.14))
                                            : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHidden(line.text.isEmpty)
                        .accessibilityHint("Plays the song from this line")
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                    Color.clear.frame(height: 44)
                }
                .scrollTargetLayout()
                .padding(.horizontal, 6)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: current)
            }
            .scrollIndicators(.hidden)
            .scrollPosition($position, anchor: .center)
            .onScrollPhaseChange { _, newPhase in
                handleScrollPhase(newPhase)
            }
            .onChange(of: current, initial: true) { old, new in
                guard !userBrowsing || old == new else { return }
                follow(animated: old != new)
            }
            .onChange(of: lyrics) {
                resumeFollowingNow()
                follow(animated: false)
            }
            .onDisappear {
                resumeFollowTask?.cancel()
                resumeFollowTask = nil
            }

            Divider().opacity(0.45)

            HStack(spacing: 6) {
                if let source = lyrics.source {
                    Text(LocalizedStringKey(source))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Button {
                        extras.adjustLyricsOffset(by: -LyricsOffsetStore.step, for: videoID)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 9, weight: .semibold))
                            .frame(width: 18, height: 16)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Delay lyrics by 0.5 s")
                    .accessibilityLabel("Delay lyrics by 0.5 s")

                    Button {
                        extras.resetLyricsOffset(for: videoID)
                    } label: {
                        Text(LyricsOffsetStore.formatted(offset))
                            .font(.system(size: 10, weight: offset == 0 ? .regular : .semibold).monospacedDigit())
                            .foregroundStyle(offset == 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.tint))
                            .frame(minWidth: 34)
                    }
                    .buttonStyle(.plain)
                    .disabled(offset == 0)
                    .help("Reset lyrics timing")
                    .accessibilityLabel("Reset lyrics timing")

                    Button {
                        extras.adjustLyricsOffset(by: LyricsOffsetStore.step, for: videoID)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 9, weight: .semibold))
                            .frame(width: 18, height: 16)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Advance lyrics by 0.5 s")
                    .accessibilityLabel("Advance lyrics by 0.5 s")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
        }
    }

    private func handleScrollPhase(_ phase: ScrollPhase) {
        switch phase {
        case .interacting, .tracking:
            resumeFollowTask?.cancel()
            resumeFollowTask = nil
            userBrowsing = true
        case .decelerating:
            if userBrowsing {
                resumeFollowTask?.cancel()
                resumeFollowTask = nil
            }
        case .idle:
            guard userBrowsing else { return }
            resumeFollowTask?.cancel()
            resumeFollowTask = Task {
                try? await Task.sleep(for: .milliseconds(3500))
                guard !Task.isCancelled else { return }
                userBrowsing = false
                follow(animated: true)
            }
        case .animating:
            break
        }
    }

    private func resumeFollowingNow() {
        resumeFollowTask?.cancel()
        resumeFollowTask = nil
        userBrowsing = false
    }

    private func follow(animated: Bool) {
        withAnimation(animated && !reduceMotion ? .smooth(duration: 0.45) : nil) {
            position.scrollTo(id: current ?? 0, anchor: .center)
        }
    }
}

private struct MenuBarPlainLyrics: View {
    let lyrics: Lyrics

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { _, line in
                    Text(line.text)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary.opacity(0.88))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: line.text.isEmpty ? 6 : nil)
                }
                if let source = lyrics.source {
                    Text(LocalizedStringKey(source))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .scrollIndicators(.automatic)
    }
}
