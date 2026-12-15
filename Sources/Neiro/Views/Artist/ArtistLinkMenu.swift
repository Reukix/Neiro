import SwiftUI

/// The hero's round "⋯": shares an artist's page on YouTube Music, or copies its link.
struct ArtistLinkMenu: View {
    /// Their page (`UC…`).
    let browseID: String

    var body: some View {
        if let link {
            Menu {
                ShareLink(item: link)
                Button("Copy Link", systemImage: "link", action: copyLink)
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .menuStyle(.button)
            .buttonBorderShape(.circle)
            .menuIndicator(.hidden)
            .labelStyle(.iconOnly)
        }
    }

    private var link: URL? { URL(string: "https://music.youtube.com/channel/\(browseID)") }

    private func copyLink() {
        guard let link else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link.absoluteString, forType: .string)
    }
}
