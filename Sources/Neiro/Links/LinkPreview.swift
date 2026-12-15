import SwiftUI
import YTMKit

/// The Open Link sheet's look at what's typed: the link's cover, title and kind, and for one with a time,
/// whether to start there; why it won't play; that it's looking; or that it isn't a YouTube link.
struct LinkPreview: View {
    let text: String
    let found: Result<LinkTarget, any Error>?
    @Binding var startsWhereLinkSays: Bool

    var body: some View {
        switch found {
        case .success(let target):
            HStack(spacing: 12) {
                ArtworkView(url: target.item.thumbnails.url(atLeast: 192))
                    .frame(width: target.item.track?.isVideo == true ? 96 : 54, height: 54)
                    .clipShape(target.item.isArtist ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 6)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: target.item.title).fontWeight(.semibold).lineLimit(1)
                    Text(verbatim: target.kind).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    if let start = target.start {
                        Toggle("Start at \(timeText(Double(start))), as the link says", isOn: $startsWhereLinkSays)
                            .font(.callout)
                            .padding(.top, 3)
                    }
                }
            }
        case .failure(let error):
            Label(linkFailure(error), systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
        case nil:
            if YouTubeLink(text) != nil {
                ProgressView().controlSize(.small).accessibilityLabel("Looking up the link")
            } else if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("Not a YouTube or YouTube Music link.").foregroundStyle(.secondary)
            }
        }
    }
}
