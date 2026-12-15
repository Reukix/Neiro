import ImageIO
import SwiftUI
import YTMKit

/// A comment's GIF under its words, in its own shape, at most 240 pt wide (less in a narrow panel): shimmering at
/// that size while it comes, "GIF unavailable" if it won't, its first frame under Reduce Motion. ImageIO's own
/// animator plays it a frame at a time (YouTube's are animated WebP, ~100 frames: decoding them all up front would be
/// ~60 MB a GIF).
struct CommentGIF: View {
    let gif: Comment.GIF
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frame: CGImage?
    @State private var failed = false

    /// Tells the animator to stop: it can only be told from its own callback, at the next frame.
    private final class Playback {
        var isStopped = false
    }

    var body: some View {
        if failed {
            Text("GIF unavailable")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        } else {
            let hasSize = gif.width > 0 && gif.height > 0
            ZStack {
                if let frame {
                    Image(decorative: frame, scale: 1).resizable()
                } else {
                    Rectangle().shimmering().foregroundStyle(.fill.tertiary)
                }
            }
            // Its own shape, at most 240 pt (or its own width) and never wider than the panel lets it be.
            .aspectRatio(hasSize ? CGFloat(gif.width) / CGFloat(gif.height) : 1.5, contentMode: .fit)
            .frame(maxWidth: hasSize ? min(240, CGFloat(gif.width)) : 240, alignment: .leading)
            .clipShape(.rect(cornerRadius: 12))
            .padding(.top, 4)
            .accessibilityElement()
            .accessibilityLabel("GIF")
            .task(id: reduceMotion) { await play(still: reduceMotion) }
        }
    }

    /// Plays it while it's on screen (a lazy list lets rows go as they scroll away), or shows its first frame.
    private func play(still: Bool) async {
        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(from: gif.url)
        } catch {
            if !Task.isCancelled { failed = true }
            return
        }
        guard !Task.isCancelled else { return }
        if still {
            let source = CGImageSourceCreateWithData(data as CFData, nil)
            frame = source.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
            failed = frame == nil
            return
        }
        let playback = Playback()
        // Called on the main queue, a frame at a time, at the GIF's own pace.
        let status = CGAnimateImageDataWithBlock(data as CFData, nil) { _, image, stop in
            if playback.isStopped { stop.pointee = true } else { frame = image }
        }
        guard status == noErr else { failed = true; return }
        // ponytail: hour-long sleeps until the task is cancelled (off screen, or Reduce Motion changed).
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
        playback.isStopped = true
    }
}
