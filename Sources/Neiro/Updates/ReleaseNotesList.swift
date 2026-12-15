import SwiftUI

/// What's new since the installed version, one release after another, newest first.
struct ReleaseNotesList: View {
    let notes: [ReleaseNotes]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if notes.isEmpty {
                    Text("This release has no notes.").foregroundStyle(.secondary)
                }
                ForEach(notes, content: ReleaseNotesEntry.init)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .frame(height: 260)
        .background(.fill.quinary, in: .rect(cornerRadius: 8))
    }
}
