import SwiftUI

/// A name that opens its page (an artist, an album): plain text, underlined under the pointer. No
/// link pointer: the page it opens takes it away under the pointer, and SwiftUI then leaves the hand
/// on for the whole window.
struct RowLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowLink(configuration: configuration)
    }

    private struct RowLink: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .underline(hovering)
                .opacity(configuration.isPressed ? 0.7 : 1)
                .onHover { hovering = $0 }
        }
    }
}
