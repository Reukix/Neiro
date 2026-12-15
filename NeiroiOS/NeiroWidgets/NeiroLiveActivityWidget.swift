import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

/// Real-time Dynamic Island & Lock Screen Live Activity displaying album cover thumbnail,
/// live synced bilingual lyrics, GPU-ticking progress bar, and interactive playback controls.
struct NeiroLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NeiroNowPlayingAttributes.self) { context in
            LockScreenLiveActivityView(state: context.state)
                .activityBackgroundTint(Color(red: 0.08, green: 0.07, blue: 0.11).opacity(0.88))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "neiro://nowplaying"))
        } dynamicIsland: { context in
            let state = context.state
            let accent = Color(red: state.accentR, green: state.accentG, blue: state.accentB)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    thumbnailView(data: state.thumbnailJPEG, size: 46, cornerRadius: 10, accent: accent)
                        .padding(.leading, 2)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 10) {
                        Button(intent: NeiroPreviousTrackIntent()) {
                            Image(systemName: "backward.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 28, height: 28)
                                .background(.white.opacity(0.14), in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button(intent: NeiroTogglePlaybackIntent()) {
                            Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.black)
                                .frame(width: 30, height: 30)
                                .background(.white, in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button(intent: NeiroNextTrackIntent()) {
                            Image(systemName: "forward.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 28, height: 28)
                                .background(.white.opacity(0.14), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.trailing, 2)
                }

                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.title)
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(state.artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let lyric = state.liveLyric, !lyric.isEmpty {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(lyric)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                if let trans = state.translation, !trans.isEmpty {
                                    Text(trans)
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.70))
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        liveProgressBar(state: state, accent: accent)
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                thumbnailView(data: state.thumbnailJPEG, size: 22, cornerRadius: 5, accent: accent)
            } compactTrailing: {
                Image(systemName: state.isPlaying ? "waveform" : "pause.fill")
                    .font(.caption2.bold())
                    .foregroundStyle(accent)
                    .padding(.trailing, 2)
            } minimal: {
                thumbnailView(data: state.thumbnailJPEG, size: 22, cornerRadius: 11, accent: accent)
            }
            .widgetURL(URL(string: "neiro://nowplaying"))
            .keylineTint(accent)
        }
    }

    @ViewBuilder
    private func liveProgressBar(state: NeiroNowPlayingAttributes.ContentState, accent: Color) -> some View {
        if let interval = state.playbackInterval {
            ProgressView(timerInterval: interval, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.linear)
            .tint(accent)
        } else {
            ProgressView(value: state.progressFraction)
                .progressViewStyle(.linear)
                .tint(accent)
        }
    }

    @ViewBuilder
    private func thumbnailView(data: Data?, size: CGFloat, cornerRadius: CGFloat, accent: Color) -> some View {
        if let data, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(accent.gradient)
                .frame(width: size, height: size)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: max(10, size * 0.45), weight: .bold))
                        .foregroundStyle(.white)
                }
        }
    }
}

private struct LockScreenLiveActivityView: View {
    let state: NeiroNowPlayingAttributes.ContentState

    private var accent: Color {
        Color(red: state.accentR, green: state.accentG, blue: state.accentB)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if let data = state.thumbnailJPEG, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(accent.gradient)
                        .frame(width: 48, height: 48)
                        .overlay {
                            Image(systemName: "music.note")
                                .font(.headline)
                                .foregroundStyle(.white)
                        }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title)
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(state.artist)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                HStack(spacing: 8) {
                    Button(intent: NeiroPreviousTrackIntent()) {
                        Image(systemName: "backward.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.white.opacity(0.88))
                            .frame(width: 30, height: 30)
                            .background(.white.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button(intent: NeiroTogglePlaybackIntent()) {
                        Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(.black)
                            .frame(width: 34, height: 34)
                            .background(.white, in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button(intent: NeiroNextTrackIntent()) {
                        Image(systemName: "forward.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.white.opacity(0.88))
                            .frame(width: 30, height: 30)
                            .background(.white.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if let lyric = state.liveLyric, !lyric.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lyric)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if let trans = state.translation, !trans.isEmpty {
                        Text(trans)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                }
            }

            if let interval = state.playbackInterval {
                ProgressView(timerInterval: interval, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(accent)
            } else {
                ProgressView(value: state.progressFraction)
                    .progressViewStyle(.linear)
                    .tint(accent)
            }
        }
        .padding(14)
    }
}
