import SwiftUI

/// After a save, a remove or a new playlist, as in the design: the (first) song's cover, "Added to Night Drive"
/// or "Added 4 songs to Night Drive", and Undo (as Edit ▸ Undo, ⌘Z). It goes after a few seconds, unless the
/// pointer is on it.
struct PlaylistChangeBanner: View {
    @Environment(Account.self) private var account
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let saver = account.saver
        ZStack {
            if let change = saver.change {
                banner(change)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 16)))
                    // Hovering, the id is nil: the wait starts again once the pointer leaves.
                    .task(id: hovering ? nil : change.id) {
                        guard !hovering, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
                        saver.hide(change.id)
                    }
            }
        }
        .animation(.snappy(duration: 0.25), value: saver.change?.id)
        .onChange(of: saver.change?.id) { hovering = false }   // a banner going under the pointer never hears it leave
    }

    private func banner(_ change: PlaylistChange) -> some View {
        HStack(spacing: 10) {
            ArtworkView(url: change.art ?? change.songs.first?.artworkURL)
                .frame(width: 28, height: 28)
                .clipShape(.rect(cornerRadius: 5))
            message(change).lineLimit(1)
            if change.canUndo {
                Divider().frame(height: 20)
                Button(action: account.saver.undo) {
                    HStack(spacing: 6) {
                        Text("Undo").fontWeight(.semibold)
                        Text("⌘Z").font(.system(size: 12)).foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    .padding(.horizontal, 10)
                }
                .buttonStyle(GlyphButtonStyle(size: 28))
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, change.canUndo ? 6 : 14)
        .frame(height: 44)
        .modifier(PlayerSurface(cornerRadius: 14))
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
    }

    private func message(_ change: PlaylistChange) -> Text {
        let name = Text(verbatim: change.playlist).fontWeight(.semibold), many = change.songs.count > 1
        return switch change.kind {
        case .added where many: Text("Added \(change.count) to \(name)")
        case .added: Text("Added to \(name)")
        case .removed where many: Text("Removed \(change.count) from \(name)")
        case .removed: Text("Removed from \(name)")
        case .alreadyIn: Text("Already in \(name)")
        case .saved: Text("Saved \(change.count) to \(name)")
        case .gone: Text("\(name) is no longer on YouTube Music")
        }
    }
}
