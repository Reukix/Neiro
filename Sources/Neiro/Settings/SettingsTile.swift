import SwiftUI

/// A picture to pick, with its name under it, like the tiles in System Settings › Appearance.
struct SettingsTile<Picture: View>: View {
    let title: LocalizedStringResource
    let isSelected: Bool
    var size = CGSize(width: 66, height: 44)
    let action: () -> Void
    @ViewBuilder let picture: Picture

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                picture
                    .frame(width: size.width, height: size.height)
                    .clipShape(.rect(cornerRadius: 7))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator),
                                          lineWidth: isSelected ? 2.5 : 1)
                    }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
