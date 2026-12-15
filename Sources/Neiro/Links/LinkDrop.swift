import SwiftUI
import YTMKit

extension View {
    /// A YouTube or YouTube Music link dropped here (from Safari, Messages, Slack) does `action`, or what
    /// it can if not that (an artist only opens); outlined while one's over it. One that won't play opens
    /// the Open Link sheet, which says why.
    func linkDrop(_ action: LinkAction, cornerRadius: CGFloat) -> some View {
        modifier(LinkDrop(action: action, cornerRadius: cornerRadius))
    }
}

private struct LinkDrop: ViewModifier {
    let action: LinkAction
    let cornerRadius: CGFloat
    @Environment(Player.self) private var player
    @Environment(\.page) private var page
    @Environment(\.showsNowPlaying) private var showsNowPlaying
    @Environment(\.openLink) private var openLink
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(.tint, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: { YouTubeLink($0.absoluteString) != nil }),
                      let link = YouTubeLink(url.absoluteString) else { return false }
                drop(link, url.absoluteString)
                return true
            } isTargeted: { isTargeted = $0 }
    }

    private func drop(_ link: YouTubeLink, _ text: String) {
        Task {
            do {
                let target = try await ytm.open(link)
                target.perform(target.actions.contains(action) ? action : target.actions[0], on: player) { page in
                    showsNowPlaying?.wrappedValue = false
                    self.page?.wrappedValue = page
                }
            } catch {
                openLink?.wrappedValue = OpenLinkRequest(text: text)
            }
        }
    }
}
