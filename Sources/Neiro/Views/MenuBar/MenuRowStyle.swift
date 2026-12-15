import SwiftUI

/// A row in the menu bar panel that acts like a menu item: full width, a soft highlight under the pointer.
struct MenuRowStyle: ButtonStyle {
    var height: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, height: height)
    }

    private struct Row: View {
        let configuration: Configuration
        let height: CGFloat
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                .background(hovering && isEnabled || configuration.isPressed ? AnyShapeStyle(.fill.tertiary)
                                : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(.rect)
                .onHover { hovering = $0 }
        }
    }
}
