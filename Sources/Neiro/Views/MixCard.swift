import SwiftUI
import YTMKit

/// A mix as a wide card: its picture, darkened toward the bottom under its name.
struct MixCard: View {
    let item: ShelfItem

    var body: some View {
        Color.clear
            .frame(height: 120)
            .overlay { ArtworkView(url: item.thumbnails.url(atLeast: 400)) }
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                Text(item.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(12)
            }
            .clipShape(.rect(cornerRadius: 14))
            .shadow(color: .black.opacity(0.3), radius: 12, y: 10)
            .modifier(CardHover())
    }
}
