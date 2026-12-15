import SwiftUI
import YTMKit

/// A channel's head (a label's, a podcaster's, a YouTuber's), as in the design: its banner as it is across the top,
/// fading into the page, its round picture over the banner's lower edge, then "Channel", its name and subscribers,
/// Subscribe and ⋯. No Play or Shuffle: a channel has no songs list.
struct ChannelHero: View {
    let artist: ArtistPage
    /// Its page (`UC…`), for its link.
    let browseID: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: 210)
                .overlay { ArtworkView(url: artist.banner.url(atLeast: 1400)) }
                .clipped()
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0.5), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .accessibilityHidden(true)
            HStack(alignment: .bottom, spacing: 18) {
                ArtworkView(url: artist.portrait.url(atLeast: 300))
                    .frame(width: 104, height: 104)
                    .clipShape(.circle)
                    .background(.background, in: .circle.inset(by: -3))
                    .shadow(color: .black.opacity(0.4), radius: 15, y: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Channel").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                    Text(artist.name).font(.system(size: 36, weight: .heavy)).lineLimit(1)
                    if let subscribers = artist.subscribers {
                        Text("\(subscribers) subscribers").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .padding(.bottom, 4)
                Spacer(minLength: 12)
                HStack(spacing: 8) {
                    if let channelID = artist.channelID {
                        SubscribeButton(channelID: channelID, isSubscribed: artist.isSubscribed)
                            .id(channelID)   // a fresh one for each channel, as the page is reused
                    }
                    ArtistLinkMenu(browseID: browseID)
                }
                .buttonStyle(.bordered)
                .tint(.primary)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .fontWeight(.semibold)
                .padding(.bottom, 8)
            }
            .padding(.horizontal, 24)
            .padding(.top, -46)
        }
        .clipShape(.rect(cornerRadius: 22))
    }
}
