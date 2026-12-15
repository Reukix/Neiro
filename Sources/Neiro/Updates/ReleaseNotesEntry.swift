import SwiftUI

/// One release's notes: its version and date, then each git-cliff group (Features, Bug Fixes…) and
/// its bullets. Bullets are commit messages, so their `code` and **bold** are rendered.
struct ReleaseNotesEntry: View {
    let notes: ReleaseNotes

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("v\(notes.version)").font(.headline)
                if let date = notes.date {
                    Text(date, format: .dateTime.day().month().year()).foregroundStyle(.secondary)
                }
            }
            ForEach(notes.sections, id: \.title) { section in
                VStack(alignment: .leading, spacing: 4) {
                    if !section.title.isEmpty {
                        Text(section.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("•").foregroundStyle(.secondary).accessibilityHidden(true)
                            Text((try? AttributedString(markdown: item)) ?? AttributedString(item))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }
}
