import SwiftUI
import YTMKit

/// Edit Details, from the header's pencil or its "…" menu: the account's own playlist's name, description and who
/// can see it. Nothing changes until Save (Return); Cancel or Esc leaves it as it was.
struct PlaylistDetailsForm: View {
    let songs: PlaylistSongs
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var about = ""
    @State private var privacy = PlaylistPrivacy.private
    @FocusState private var naming: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            field("Name") {
                TextField("Name", text: $name).focused($naming)
            }
            field("Description") {
                TextField("Description", text: $about, prompt: Text("Add a description"), axis: .vertical)
                    .lineLimit(3, reservesSpace: true)
            }
            if songs.privacy != nil {
                field("Who can see it") {
                    Picker("Who can see it", selection: $privacy) {
                        ForEach(PlaylistPrivacy.allCases, id: \.self) { privacy in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(privacy.title)
                                Text(privacy.audience).font(.caption).foregroundStyle(.secondary)
                            }
                            .tag(privacy)
                        }
                    }
                    .pickerStyle(.radioGroup)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmed(name).isEmpty)
            }
        }
        .labelsHidden()
        .padding(16)
        .frame(width: 290)
        .onAppear {
            name = songs.title
            about = songs.about
            privacy = songs.privacy ?? .private
            naming = true
        }
    }

    /// A field under its name, as in the design: the name is for the eye; VoiceOver reads the field's own label.
    private func field(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            content()
        }
    }

    private func save() {
        songs.save(title: trimmed(name), about: trimmed(about), privacy: songs.privacy == nil ? nil : privacy)
        dismiss()
    }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
