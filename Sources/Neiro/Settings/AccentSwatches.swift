import SwiftUI

/// The accent colors as System Settings shows them: dots, System first as a rainbow, followed by
/// Neiro's signature Moon Gold and macOS's standard palette.
struct AccentSwatches: View {
    @Binding var selection: AccentChoice

    var body: some View {
        HStack(spacing: 8) {
            ForEach(AccentChoice.allCases) { choice in
                Button { selection = choice } label: {
                    Circle()
                        .fill(choice.color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(AngularGradient(
                            colors: [.red, .orange, .yellow, .green, .blue, .purple, .red], center: .center)))
                        .frame(width: 16, height: 16)
                        .overlay {
                            Circle().strokeBorder(.primary.opacity(0.14), lineWidth: 0.5)
                        }
                        .overlay {
                            if selection == choice { Circle().fill(.white).frame(width: 6, height: 6) }
                        }
                }
                .buttonStyle(.plain)
                .help(choice.title)
                .accessibilityLabel(Text(choice.title))
                .accessibilityAddTraits(selection == choice ? .isSelected : [])
            }
        }
    }
}
