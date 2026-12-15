import AppIntents
import SwiftUI
import WidgetKit

struct NeiroQuickEntry: TimelineEntry {
    let date: Date
}

struct NeiroQuickProvider: TimelineProvider {
    func placeholder(in context: Context) -> NeiroQuickEntry {
        NeiroQuickEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (NeiroQuickEntry) -> Void) {
        completion(NeiroQuickEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NeiroQuickEntry>) -> Void) {
        let entry = NeiroQuickEntry(date: .now)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

/// Home Screen (Small / Medium) & Lock Screen Accessory widget providing one-tap playback controls
/// and deep links into Now Playing, Liked Songs, Offline Downloads, and Search.
struct NeiroQuickLaunchWidget: Widget {
    let kind: String = "NeiroQuickLaunchWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NeiroQuickProvider()) { _ in
            NeiroQuickLaunchView()
        }
        .configurationDisplayName("Neiro Music")
        .description("Quickly resume music or jump to Liked Songs and Offline Downloads.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

private struct NeiroQuickLaunchView: View {
    @Environment(\.widgetFamily) private var family

    private let crimson = Color(red: 0.980, green: 0.141, blue: 0.235)
    private let deepRose = Color(red: 0.42, green: 0.05, blue: 0.14)

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "music.note")
                    .font(.title3.bold())
            }
            .widgetURL(URL(string: "neiro://nowplaying"))
            .containerBackground(.clear, for: .widget)

        case .accessoryRectangular:
            HStack(spacing: 8) {
                Image(systemName: "waveform.circle.fill")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Neiro")
                        .font(.headline)
                    Text("Tap to play music")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .widgetURL(URL(string: "neiro://nowplaying"))
            .containerBackground(.clear, for: .widget)

        case .systemSmall:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "waveform")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(.white.opacity(0.22), in: Circle())
                    Spacer()
                    Text("Neiro")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.88))
                }

                Spacer()

                Text("Listen Now")
                    .font(.headline.bold())
                    .foregroundStyle(.white)

                HStack(spacing: 8) {
                    Button(intent: NeiroTogglePlaybackIntent()) {
                        Image(systemName: "playpause.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(.white, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button(intent: NeiroNextTrackIntent()) {
                        Image(systemName: "forward.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 32)
                            .background(.white.opacity(0.22), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .widgetURL(URL(string: "neiro://nowplaying"))
            .containerBackground(for: .widget) {
                LinearGradient(
                    colors: [crimson, deepRose],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

        default:
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Neiro", systemImage: "waveform")
                        .font(.headline.bold())
                        .foregroundStyle(.white)

                    Spacer()

                    HStack(spacing: 8) {
                        Button(intent: NeiroPreviousTrackIntent()) {
                            Image(systemName: "backward.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(.white.opacity(0.2), in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button(intent: NeiroTogglePlaybackIntent()) {
                            Image(systemName: "playpause.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.black)
                                .frame(width: 34, height: 30)
                                .background(.white, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button(intent: NeiroNextTrackIntent()) {
                            Image(systemName: "forward.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(.white.opacity(0.2), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 2)

                HStack(spacing: 8) {
                    quickTile(title: "Now Playing", icon: "play.circle.fill", url: "neiro://nowplaying")
                    quickTile(title: "Liked", icon: "hand.thumbsup.fill", url: "neiro://liked")
                    quickTile(title: "Downloads", icon: "arrow.down.circle.fill", url: "neiro://downloads")
                    quickTile(title: "Search", icon: "magnifyingglass", url: "neiro://search")
                }
            }
            .containerBackground(for: .widget) {
                LinearGradient(
                    colors: [crimson, deepRose, Color(red: 0.14, green: 0.04, blue: 0.09)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private func quickTile(title: String, icon: String, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}
