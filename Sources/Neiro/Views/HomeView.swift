import SwiftUI
import YTMKit

/// Home: mood chips, then shelves; more shelves load as you reach the end.
struct HomeView: View {
    @State private var chips: [MoodChip] = []
    @State private var chip: MoodChip?
    @State private var shelves: [Shelf] = []
    @State private var continuation: String?
    @State private var error: String?
    @Environment(Player.self) private var player
    /// Cards across, from the width: six in a 1280-pt window (988 pt of page).
    @State private var columns = 6

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if !chips.isEmpty { chipRow }
                // Kept on this Mac, so it's there at once; with nothing played yet, it isn't.
                if !recent.isEmpty {
                    ShelfView(shelf: Shelf(title: "Recently played", items: recent), eyebrow: greeting,
                              columns: columns, cardsOnly: true, startsRadio: true)
                    if shelves.isEmpty { feedStatus.frame(maxWidth: .infinity).padding(.top, 40) }
                }
                ForEach(shelves) { shelf in
                    let first = recent.isEmpty && shelf.id == shelves.first?.id
                    ShelfView(shelf: shelf, eyebrow: first ? greeting : nil, columns: columns, startsRadio: true)
                        .task { if shelf.id == shelves.last?.id { await loadMore() } }
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
        }
        .shelfColumns($columns)
        .pageStatus {
            if recent.isEmpty, shelves.isEmpty { feedStatus }   // with Recently played up, it goes under it
        }
        .navigationTitle(chip?.title ?? "Home")
        .task(id: chip) { await load() }
    }

    private var recent: [ShelfItem] { chip == nil ? player.recent.items : [] }

    /// Home's feed loading, or why it didn't.
    @ViewBuilder private var feedStatus: some View {
        if let error {
            ContentUnavailableView("Couldn't load Home", systemImage: "wifi.exclamationmark", description: Text(error))
        } else if shelves.isEmpty {
            ProgressView()
        }
    }

    private var chipRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(chips, id: \.params) { item in
                    Toggle(item.title, isOn: $chip[selects: item])
                        .toggleStyle(ChipStyle())
                }
            }
        }
        .scrollIndicators(.never)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    private func load() async {
        let requestedChip = chip
        error = nil
        shelves = []
        continuation = nil
        do {
            let page = try await ytm.home(chip: requestedChip)
            guard !Task.isCancelled, chip == requestedChip else { return }
            if requestedChip == nil { chips = page.chips }
            // Lay out the incoming shelves without animating the nested grids' placement.
            shelves = page.shelves
            continuation = page.continuation
        } catch is CancellationError {
        } catch {
            guard chip == requestedChip else { return }
            self.error = error.localizedDescription
        }
    }

    private func loadMore() async {
        let requestedChip = chip
        guard let token = continuation else { return }
        continuation = nil
        do {
            let page = try await ytm.home(continuation: token)
            guard !Task.isCancelled, chip == requestedChip else { return }
            shelves += page.shelves
            continuation = page.continuation
        } catch is CancellationError {
            if chip == requestedChip && continuation == nil { continuation = token }
        } catch {
            if chip == requestedChip { continuation = token }   // tried again when the last shelf next appears
        }
    }
}

extension Optional where Wrapped: Hashable {
    /// Whether this holds `value`; setting true selects it, false clears it. For one-of-many toggles.
    subscript(selects value: Wrapped) -> Bool {
        get { self == value }
        set { self = newValue ? value : nil }
    }
}

/// A mood chip: a soft capsule, filled with the text colour while it's chosen.
private struct ChipStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .fontWeight(.medium)
                .padding(.horizontal, 13)
                .frame(height: 28)
                .foregroundStyle(configuration.isOn ? AnyShapeStyle(Color.canvas) : AnyShapeStyle(.primary))
                .background(configuration.isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.fill.tertiary), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}
