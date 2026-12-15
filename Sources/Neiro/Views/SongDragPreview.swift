import SwiftUI
import YTMKit

/// What the pointer carries while songs drag: the one picked up, lifted, with how many go when it's more than one.
struct SongDragPreview: View {
    let track: Track
    let count: Int

    var body: some View {
        HStack(spacing: 10) {
            ArtworkView(url: track.thumbnails.url(atLeast: 64))
                .frame(width: 32, height: 32)
                .clipShape(.rect(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title).fontWeight(.medium)
                Text(track.artists.map(\.name).formatted()).font(.callout).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            if count > 1 {
                Text(count, format: .number)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(.red, in: .capsule)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: 300, height: 46, alignment: .leading)
        .background(.regularMaterial, in: .rect(cornerRadius: 8))
    }
}
