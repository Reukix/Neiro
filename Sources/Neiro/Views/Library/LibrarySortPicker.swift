import SwiftUI
import YTMKit

/// "Sort by [Recently saved ⌃⌄]": a library page's orders, YouTube Music's own, in a pop-up button.
struct LibrarySortPicker: View {
    let sorts: [LibrarySort]
    @Binding var selection: LibrarySort?

    var body: some View {
        HStack(spacing: 10) {
            Text("Sort by")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)   // the picker's own label says it
            Picker("Sort by", selection: $selection) {
                ForEach(sorts, id: \.self) { sort in
                    Text(sort.title).tag(Optional(sort))
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }
}
