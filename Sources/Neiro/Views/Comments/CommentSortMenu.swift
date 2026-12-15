import SwiftUI
import YTMKit

/// Top or Newest, as YouTube names them: a menu from a small chip at the top right of Comments.
struct CommentSortMenu: View {
    let comments: SongComments

    var body: some View {
        @Bindable var comments = comments
        let sorts = comments.sorts
        let title = sorts.first(where: \.isSelected)?.title ?? sorts.first?.title ?? String(localized: "Top")
        Menu {
            Picker("Sort Comments", selection: $comments.sortToken) {
                ForEach(sorts) { Text($0.title).tag($0.token) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease")
                Text(title)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(.white.opacity(0.12), in: .capsule)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(GlyphButtonStyle(size: 28))
        .fixedSize()
        .disabled(sorts.count < 2 || comments.isSorting)
        .help("Sort comments")
        .accessibilityLabel("Sort comments")
        .accessibilityValue(title)
    }
}
