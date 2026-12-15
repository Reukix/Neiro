import SwiftUI

/// The sidebar's Playlists heading, as in the design: a small secondary + (New Playlist) at its end that
/// shows under the pointer, with the keyboard on it, or always with VoiceOver or Switch Control.
struct PlaylistsHeading: View {
    let newPlaylist: () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var hovering = false
    @State private var hoveringPlus = false
    @FocusState private var plusHasFocus: Bool

    var body: some View {
        HStack {
            Text("Playlists")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button("New Playlist", systemImage: "plus", action: newPlaylist)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hoveringPlus ? .primary : .secondary)
                .frame(width: 20, height: 20)
                .background(hoveringPlus ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.clear),
                            in: .rect(cornerRadius: 6))
                .contentShape(.rect(cornerRadius: 6))
                .onHover { hoveringPlus = $0 }
                .focused($plusHasFocus)
                .help("New Playlist")
                .opacity(hovering || plusHasFocus || voiceOver || switchControl ? 1 : 0)
        }
        .padding(EdgeInsets(top: 14, leading: 10, bottom: 4, trailing: 4))
        .contentShape(.rect)
        .onHover { hovering = $0 }
    }
}
