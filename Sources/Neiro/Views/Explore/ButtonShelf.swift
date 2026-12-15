import SwiftUI
import YTMKit

/// Buttons that open pages. Explore's own (no heading) sit three across, big, with an icon in
/// the accent; moods and genres are chips four across with their colour as a dot, two rows of
/// them until See all.
struct ButtonShelf: View {
    let shelf: Shelf
    @Environment(\.page) private var page
    @State private var expanded = false

    var body: some View {
        let buttons = shelf.items.compactMap(\.button)
        let isNav = shelf.title == nil
        VStack(alignment: .leading, spacing: 10) {
            if let title = shelf.title {
                HStack(alignment: .bottom) {
                    Text(title).font(.system(size: 22, weight: .bold))
                    Spacer()
                    if buttons.count > 8 {
                        Button(action: toggleExpanded) {
                            Text(expanded ? "Show less" : "See all")
                                .font(.callout.weight(.semibold))
                                .padding(.horizontal, 12)
                        }
                        .buttonStyle(GlyphButtonStyle(size: 28, onGlass: true))
                    }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: isNav ? 12 : 10), count: isNav ? 3 : 4),
                      spacing: isNav ? 12 : 10) {
                ForEach(isNav || expanded ? buttons : Array(buttons.prefix(8)), id: \.self) { button in
                    Button { open(button) } label: {
                        BrowseButtonLabel(button: button, isNav: isNav)
                    }
                    .buttonStyle(ChipButtonStyle(cornerRadius: isNav ? 12 : 10))
                }
            }
        }
    }

    private func toggleExpanded() {
        withAnimation(.smooth) { expanded.toggle() }
    }

    private func open(_ button: BrowseButton) {
        page?.wrappedValue = .browse(button.browseID, params: button.params)
    }
}
