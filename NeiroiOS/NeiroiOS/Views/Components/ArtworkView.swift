import SwiftUI

/// Rounded album/artist artwork image with smooth fade-in and subtle placeholder.
struct ArtworkView: View {
    let url: URL?
    var cornerRadius: CGFloat = 8
    var isCircular = false

    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeInOut(duration: 0.2))) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFill()
            default:
                Rectangle()
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: isCircular ? "person.fill" : "music.note")
                            .font(.title3)
                            .foregroundStyle(.tertiary)
                    }
            }
        }
        .clipped()
        .clipShape(isCircular ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
    }
}
