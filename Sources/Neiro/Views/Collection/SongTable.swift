import AppKit
import SwiftUI
import YTMKit

/// Songs as a table: Title (with the cover), Artist, Album, Time, and a "…" menu on hover. An album's is
/// numbered instead: #, Title, Time. Rows are chosen as in Finder and Music (`RowSelection`), in the Mac's own
/// selection colour; ⌘A chooses them all and Escape none. A double-click or Return plays; a song menu and ⇧⌘S
/// act on every row chosen. On the account's own playlist (`shaping`) each row has a handle: rows drag to a new
/// place, several at once, ⌥⌘↑ and ⌥⌘↓ move them, and ⌫ takes them out.
struct SongTable: View {
    let tracks: [Track]
    let source: String
    var numbered = false
    /// The page's, so a click on the page around the table can clear it.
    @Binding var selection: RowSelection<SongRow.ID>
    /// The account's own playlist, its songs ready to move; nil anywhere else.
    var shaping: PlaylistSongs?
    @Environment(Player.self) private var player
    @Environment(\.playOrigin) private var origin
    @Environment(\.appearsActive) private var appearsActive
    @FocusState private var hasFocus: Bool
    @State private var pointer = RowUnderPointer()
    /// File ▸ Save to Playlist… (⇧⌘S), asked with rows chosen here.
    @State private var savesSelection = false
    /// Save to Playlist, open for `saving`; it points at the first one's place in the table.
    @State private var showsSaving = false
    @State private var saving: [QueueItem] = []
    @State private var savingFrom = UnitPoint.top
    /// The songs picked up, while rows drag.
    @State private var dragging: [Track] = []
    /// Where they'd go: the gap above that row.
    @State private var gap: Int?

    /// Without `albums` (no row has one: a podcast's episodes, a playlist of videos) there's no Album column.
    static func columns(numbered: Bool, handles: Bool = false, albums: Bool = true) -> [Columns.Width] {
        let cells: [Columns.Width] = numbered ? [.fixed(28), .share(1), .fixed(56)]
            : albums ? [.share(1.5), .share(1), .share(1), .fixed(56)] : [.share(1.5), .share(1), .fixed(56)]
        return handles ? [.fixed(14)] + cells : cells
    }

    private var rowHeight: CGFloat { numbered ? 38 : 46 }

    private var albums: Bool { tracks.contains { $0.album != nil } }

    var body: some View {
        header
        let rows = tracks.enumerated().map { SongRow(index: $0.offset, track: $0.element) }
        let chosen = rows.filter { selection.contains($0.id) }
        let chosenTracks = chosen.map(\.track)
        LazyVStack(spacing: 0) {
            ForEach(rows) { row in
                let isSelected = selection.contains(row.id)
                let group = isSelected && chosen.count > 1 ? chosenTracks : [row.track]
                SongTableRow(track: row.track, number: numbered ? row.index + 1 : nil, tracks: tracks, source: source,
                             isSelected: isSelected, isEmphasized: hasFocus && appearsActive,
                             menuTracks: isSelected && chosen.count > 1 ? chosenTracks : nil,
                             click: { click(row, in: rows) },
                             toggle: { selection.click(row.id, command: true) },
                             shaping: shaping.map { PlaylistRowShaping(songs: $0, chosen: group) },
                             drag: { pickUp(row, group) }, playlist: shaping?.playlist?.browseID,
                             moves: shaping?.canMove == true, albums: albums)
            }
        }
        // A little room under the last row takes songs too, for the end. The types are always the same: a table that
        // first showed while its playlist loaded didn't take drops once it had.
        .padding(.bottom, shaping == nil ? 0 : 24)
        .contentShape(.rect)
        .onDrop(of: [PlaylistRowDrop.type, SongDrag.type],
                delegate: PlaylistRowDrop(rowHeight: rowHeight, rows: rows.count, playlist: shaping?.playlist?.browseID,
                                          ordered: shaping?.canMove == true, gap: $gap, drop: drop))
        .overlay(alignment: .topLeading) {
            if let gap {
                Capsule()
                    .fill(.tint)
                    .frame(height: 3)
                    .offset(y: CGFloat(gap) * rowHeight - 1.5)
                    .allowsHitTesting(false)
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($hasFocus)
        .onKeyPress(.escape, action: clear)
        .onKeyPress(.return) { play(chosen.first) }
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in move(press, chosenTracks) }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in remove(chosenTracks) }
        .onCommand(#selector(NSResponder.selectAll(_:))) { selection.selectAll(rows.map(\.id)) }
        .focusedValue(\.saveSelectedSongs, selection.isEmpty ? nil : $savesSelection)
        .onChange(of: savesSelection) { _, asked in
            if asked { save(chosen, of: rows.count) }
        }
        .popover(isPresented: $showsSaving, attachmentAnchor: .point(savingFrom), arrowEdge: .bottom) {
            SaveToPlaylistPopover(songs: saving)
        }
        .onContinuousHover { phase in
            guard case .active(let at) = phase, rows.indices.contains(Int(at.y / rowHeight)) else {
                pointer.row = nil
                return
            }
            pointer.row = rows[Int(at.y / rowHeight)].id
        }
        .onAppear { pointer.start(pick) }
        .onDisappear { pointer.stop() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Columns(widths: Self.columns(numbered: numbered, handles: shaping != nil, albums: albums)) {
                if shaping != nil { Color.clear }
                if numbered {
                    Text("#").frame(maxWidth: .infinity, alignment: .trailing)
                    Text("Title")
                } else {
                    Text("Title")
                    Text("Artist")
                    if albums { Text("Album") }
                }
                Text("Time").frame(maxWidth: .infinity, alignment: .trailing)
            }
            Color.clear.frame(width: 24)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: 26)
        .accessibilityHidden(true)
    }

    /// The modifier keys say how the click chooses; the second click of a double-click plays the row too.
    private func click(_ row: SongRow, in rows: [SongRow]) {
        let keys = NSEvent.modifierFlags
        let command = keys.contains(.command), shift = keys.contains(.shift)
        hasFocus = true
        selection.click(row.id, command: command, shift: shift, in: rows.map(\.id))
        if !command, !shift, (NSApp.currentEvent?.clickCount ?? 1) >= 2 { play(row.track) }
    }

    /// A right-click on a row not chosen.
    private func pick(_ row: SongRow.ID) {
        selection.pick(row)
        hasFocus = true
    }

    private func clear() -> KeyPress.Result {
        guard !selection.isEmpty else { return .ignored }
        selection.clear()
        return .handled
    }

    /// Return: the first row chosen.
    private func play(_ row: SongRow?) -> KeyPress.Result {
        guard let row else { return .ignored }
        play(row.track)
        return .handled
    }

    private func play(_ track: Track) {
        TrackActions.play(tracks, from: track, on: player, source: source, origin: origin)
    }

    /// A row picked up: the rows chosen go with it if it's one of them, else it alone, which is chosen then.
    private func pickUp(_ row: SongRow, _ group: [Track]) -> [Track] {
        if !selection.contains(row.id) { selection.pick(row.id) }
        dragging = group
        return group
    }

    /// Let go over `gap`: the rows picked up go just before the first row there that isn't one of them; songs from
    /// elsewhere on the page, just before the row there (nil: where the sort puts them).
    private func drop(_ gap: Int?, moving: Bool) {
        guard let shaping else { return }
        guard moving else {
            return shaping.add(SongDrag.carried, before: gap.flatMap { tracks.indices.contains($0) ? tracks[$0] : nil })
        }
        guard let gap, !dragging.isEmpty else { return }
        let going = Set(dragging.compactMap(\.setVideoID))
        let below = tracks[min(gap, tracks.count)...]
        shaping.move(dragging, before: below.first { !going.contains($0.setVideoID ?? "") })
        dragging = []
    }

    /// ⌥⌘↑ and ⌥⌘↓: the rows chosen, one place up or down.
    private func move(_ press: KeyPress, _ chosen: [Track]) -> KeyPress.Result {
        guard let shaping, shaping.canMove, !chosen.isEmpty, press.modifiers.contains([.option, .command]),
              press.modifiers.isDisjoint(with: [.shift, .control]) else { return .ignored }
        if press.key == .upArrow { shaping.moveUp(chosen) } else { shaping.moveDown(chosen) }
        return .handled
    }

    /// ⌫: the rows chosen go; the banner offers Undo.
    private func remove(_ chosen: [Track]) -> KeyPress.Result {
        guard let shaping, !chosen.isEmpty else { return .ignored }
        shaping.remove(chosen)
        selection.clear()
        return .handled
    }

    /// ⇧⌘S: Save to Playlist for the rows chosen, pointing at the first of `count`.
    private func save(_ chosen: [SongRow], of count: Int) {
        savesSelection = false
        guard let first = chosen.first else { return }
        savingFrom = UnitPoint(x: 0.3, y: (CGFloat(first.index) + 0.5) / CGFloat(count))
        saving = chosen.map { QueueItem($0.track) }
        showsSaving = true
    }
}
