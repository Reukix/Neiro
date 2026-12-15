import SwiftUI

/// Under the cover in the mini player's tall form: Up Next or the lyrics, picked with a segmented
/// control. It sits on the cover blurred and darkened, so it draws dark and has no ground of its own.
struct MiniPlayerPanel: View {
    @Environment(Player.self) private var player
    @AppStorage("miniPlayerPanel") private var tab = MiniPlayerPanelTab.upNext
    @Environment(SongExtras.self) private var extras

    var body: some View {
        VStack(spacing: 10) {
            Picker("Show", selection: $tab) {
                Text("Up Next").tag(MiniPlayerPanelTab.upNext)
                Text("Lyrics").tag(MiniPlayerPanelTab.lyrics)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .tint(.white.opacity(0.22))   // the chosen tab a soft chip, not the accent, as in Now Playing
            switch tab {
            case .upNext: upNext
            case .lyrics: LyricsPanel(extras: extras, compact: true)
            }
        }
        .padding(EdgeInsets(top: 10, leading: 8, bottom: 10, trailing: 8))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .controlSize(.small)
        .environment(\.colorScheme, .dark)
    }

    /// Up Next's list, as in the window and Now Playing, under a Clear.
    private var upNext: some View {
        VStack(spacing: 4) {
            HStack {
                Spacer()
                Button("Clear") { player.clearUpcoming() }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .disabled((player.index ?? -1) + 1 >= player.queue.count)
            }
            .padding(.horizontal, 4)
            UpcomingList()
        }
    }
}
