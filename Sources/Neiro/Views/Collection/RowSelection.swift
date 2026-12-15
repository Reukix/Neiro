/// The rows chosen in a list, as Finder and Music choose them: a click chooses one, ⌘-click adds one or
/// takes it out, ⇧-click chooses the run from the last row clicked (⌘⇧-click adds it), Select All chooses them
/// all.
struct RowSelection<ID: Hashable>: Equatable {
    private(set) var ids: Set<ID> = []
    /// Where a ⇧-click runs from: the row clicked (or ⌘-clicked) last. A ⇧-click leaves it, so the next one runs
    /// from the same row.
    private(set) var anchor: ID?

    var isEmpty: Bool { ids.isEmpty }

    func contains(_ id: ID) -> Bool { ids.contains(id) }

    /// A click on `id`; `order` is the list's rows, top to bottom, for a ⇧-click's run.
    mutating func click(_ id: ID, command: Bool = false, shift: Bool = false, in order: [ID] = []) {
        if shift, let anchor, let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: id) {
            let run = Set(order[min(from, to)...max(from, to)])
            ids = command ? ids.union(run) : run
            return
        }
        if !command {
            ids = [id]
        } else if ids.remove(id) == nil {
            ids.insert(id)
        }
        anchor = id
    }

    /// A right-click: a row not chosen becomes the only one, so the menu is about it; one chosen leaves them be.
    mutating func pick(_ id: ID) {
        guard !ids.contains(id) else { return }
        ids = [id]
        anchor = id
    }

    mutating func selectAll(_ order: [ID]) {
        ids = Set(order)
        if anchor == nil { anchor = order.first }
    }

    mutating func clear() {
        ids = []
        anchor = nil
    }
}
