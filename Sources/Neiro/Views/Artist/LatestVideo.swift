import SwiftUI
import YTMKit

/// The newest of their videos, big: its 16:9 picture with its title and who it's by on it, and Play over it under the
/// pointer. Clicking plays it with the rest of `videos` after it, or with its radio (`startsRadio`).
struct LatestVideo: View {
    let videos: [Track]
    let source: String
    /// It plays on its own with its radio after, as YouTube Music plays a video whose link has no list.
    var startsRadio = false
    var heading: Font = .system(size: 17, weight: .bold)
    @Environment(Player.self) private var player
    @Environment(\.playOrigin) private var origin
    @State private var hovering = false

    var body: some View {
        if let video = videos.first {
            VStack(alignment: .leading, spacing: 10) {
                Text("Latest video").font(heading)
                    .frame(minHeight: 28)   // level with the headings beside it, which have See all
                Button(action: { play(video) }) { picture(video) }
                .buttonStyle(.plain)
                .modifier(TrackActions(tracks: videos, start: video))
                .onHover { hovering = $0 }
            }
        }
    }

    private func play(_ video: Track) {
        if startsRadio {
            TrackActions.playRadio(from: video, on: player)
        } else {
            TrackActions.play(videos, from: video, on: player, source: source, origin: origin)
        }
    }

    private func picture(_ video: Track) -> some View {
        let small = URL(string: "https://i.ytimg.com/vi/\(video.videoID)/mqdefault.jpg")
        let byline = ([video.note ?? video.artists.map(\.name).joined(separator: ", ")]
            + [video.duration.map(timeText)].compactMap(\.self)).filter { !$0.isEmpty }
        return Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { ArtworkView(url: video.thumbnails.url(atLeast: 800) ?? small, fallback: small) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(video.title).font(.title3.weight(.bold)).lineLimit(2)
                    Text(byline.joined(separator: " · ")).font(.callout).opacity(0.8).lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(EdgeInsets(top: 40, leading: 16, bottom: 14, trailing: 16))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.linearGradient(colors: [.clear, .black.opacity(0.75)],
                                            startPoint: .top, endPoint: .bottom))
            }
            .overlay {
                Image(systemName: "play.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.black)
                    .frame(width: 56, height: 56)
                    .background(.white.opacity(0.92), in: .circle)
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                    .opacity(hovering ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: hovering)
            }
            .playingBars(player.current?.videoID == video.videoID, isPlaying: player.isPlaying)
            .clipShape(.rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
    }
}
