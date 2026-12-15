import SwiftUI
import YTMKit

/// Timed lyrics, as in the design: the line being sung white and held in the middle, the others
/// dimmed and blurred the further they are from it. A click on a line plays the song from it.
struct SyncedLyrics: View {
    let lyrics: Lyrics
    /// The line being sung; nil before the first.
    let current: Int?
    let textSize: LyricsTextSize
    /// The mini player's are 2/3 the size, its room between lines too.
    var scale: CGFloat = 1
    /// Room either side of the lines.
    var inset: CGFloat = 24
    /// Per-song lyrics timing adjustment in seconds, applied inversely when clicking a line to seek.
    var offset: Double = 0
    @State private var position = ScrollPosition(idType: Int.self)
    /// Pauses auto-follow briefly while the listener scrolls manually to inspect or pick another line.
    @State private var userBrowsing = false
    @State private var resumeFollowTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Before the first line starts, it's where the eye waits.
        let focus = current ?? 0
        ScrollView {
            VStack(alignment: .leading, spacing: textSize.scaled(16) * scale) {
                // Room above the first line and below the last, so each can sit in the middle.
                Color.clear.containerRelativeFrame(.vertical) { height, _ in height / 2 }
                ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { n, line in
                    // Blur clamps at distance 4 (4 × 0.6 > 2 pt), so distant lines stay constant across ticks.
                    SyncedLyricLine(
                        line: line,
                        isCurrent: n == current,
                        distance: min(abs(n - focus), 4),
                        textSize: textSize,
                        scale: scale,
                        offset: offset,
                        onSeek: resumeFollowingNow
                    )
                }
                if let source = lyrics.source {
                    LyricsSource(source: source)
                }
                Color.clear.containerRelativeFrame(.vertical) { height, _ in height / 2 }
            }
            .scrollTargetLayout()
            .padding(.horizontal, inset)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: current)
        }
        .scrollIndicators(.never)   // it scrolls itself, as the song goes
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

    /// Centres the line being sung: in one step on showing, smoothly as the song moves on.
    private func follow(animated: Bool) {
        withAnimation(animated && !reduceMotion ? .smooth(duration: 0.6) : nil) {
            position.scrollTo(id: current ?? 0, anchor: .center)
        }
    }
}
