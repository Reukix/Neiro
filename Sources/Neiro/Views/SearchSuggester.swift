import AppKit
import YTMKit

/// Keeps the field's text in step, and fills its suggestions menu.
@MainActor final class SearchSuggester: NSObject, NSTextFieldDelegate, NSTextSuggestionsDelegate {
    enum Row: Hashable {
        case search(String)
        case hit(ShelfItem)
        /// A pasted link, looked up: one of what it offers.
        case link(LinkTarget, LinkAction)
    }
    typealias SuggestionItemType = Row

    var parent: SearchField?
    var focusRequest = 0
    var clearRequest = 0
    private var lookup: Task<Void, Never>?
    /// The last link looked up, for Return with no row chosen.
    private var lastLink: (text: String, target: LinkTarget)?

    func controlTextDidChange(_ note: Notification) {
        if let field = note.object as? NSTextField { parent?.text = field.stringValue }
    }

    /// Return with no row chosen. A link does what its first row does; one that won't play is searched for.
    @objc func submit(_ field: NSTextField) {
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let link = YouTubeLink(text) {
            if let last = lastLink, last.text == text, let first = last.target.actions.first {
                return follow(last.target, first, in: field)
            }
            Task {
                if let target = try? await ytm.open(link), let first = target.actions.first {
                    follow(target, first, in: field)
                } else {
                    search(text)
                }
            }
            return
        }
        search(field.stringValue)
    }

    /// Full results for `text`, which goes into Recent unless it's a link.
    private func search(_ text: String) {
        if YouTubeLink(text) == nil { parent?.recent.add(text) }
        parent?.text = text
        parent?.search()
    }

    func textField(_ field: NSTextField, provideUpdatedSuggestions respond: @escaping (ItemResponse) -> Void) {
        lookup?.cancel()
        let typed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let link = YouTubeLink(typed) { return suggest(link, typed: typed, respond: respond) }
        let recent = parent?.recent.matching(typed) ?? []
        var now = Self.response(typed: typed, recent: recent)
        guard !typed.isEmpty else { return respond(now) }
        now.phase = .intermediate
        respond(now)
        lookup = Task {
            try? await Task.sleep(for: .milliseconds(200))   // a pause in the typing
            guard !Task.isCancelled else { return }
            let found = try? await ytm.searchSuggestions(typed)
            let hits = Array(found?.hits.prefix(3) ?? [])
            let art = await Self.art(for: hits)
            // A newer keystroke cancelled this one: its answer would be stale.
            guard !Task.isCancelled else { return }
            respond(Self.response(typed: typed, recent: recent, queries: found?.queries ?? [],
                                  hits: Array(zip(hits, art))))
        }
    }

    /// A highlighted search puts its text in the field; a hit leaves what was typed.
    func textField(_ field: NSTextField, textCompletionFor item: Item) -> String? {
        if case .search(let query) = item.representedValue { query } else { nil }
    }

    func textField(_ field: NSTextField, didSelect item: Item) {
        switch item.representedValue {
        case .search(let query):   // for a link, Search for its text: not the link
            field.stringValue = query
            search(query)
        case .hit(let hit):
            parent?.open(hit)
        case .link(let target, let action):
            follow(target, action, in: field)
        }
    }

    /// A link plays or opens, and leaves the field empty: its address has done its job.
    private func follow(_ target: LinkTarget, _ action: LinkAction, in field: NSTextField) {
        parent?.link(target, action)
        clear(field)
    }

    /// Empties the field (its ⓧ, Escape, a link followed); the cursor stays in it.
    func clear(_ field: NSTextField) {
        field.stringValue = ""
        parent?.text = ""
    }

    /// Escape with text in the field empties it, as in any macOS search field; with none, it goes on as usual.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)), let field = control as? NSTextField,
              !field.stringValue.isEmpty else { return false }
        clear(field)
        return true
    }

    /// A pasted link: what it is, under From the Link, with what it offers, then a search for its text. One
    /// that won't play says why.
    private func suggest(_ link: YouTubeLink, typed: String, respond: @escaping (ItemResponse) -> Void) {
        var search = Item(representedValue: .search(typed), title: String(localized: "Search for “\(typed)”"))
        search.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        var waiting = ItemResponse(itemSections: [ItemSection(title: String(localized: "From the Link"), items: [])])
        waiting.phase = .intermediate
        respond(waiting)
        lookup = Task {
            let rows: [Item]
            do {
                let target = try await ytm.open(link)
                let art = await Self.art(for: [target.item]).first ?? nil
                guard !Task.isCancelled else { return }
                lastLink = (typed, target)
                let actions = target.actions
                var main = Item(representedValue: .link(target, actions[0]),
                                attributedTitle: Self.title(target.item.title, weight: .semibold))
                main.secondaryTitle = target.kind
                main.image = art
                rows = [main] + actions.dropFirst().map { action in
                    var row = Item(representedValue: .link(target, action), title: action.title)
                    row.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
                    return row
                }
            } catch {
                guard !Task.isCancelled else { return }
                var row = Item(representedValue: .search(typed), attributedTitle: Self.title(
                    linkFailure(error), weight: .semibold))
                row.secondaryTitle = String(localized: "Return searches for the link instead")
                row.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
                rows = [row]
            }
            var response = ItemResponse(itemSections: [
                ItemSection(title: String(localized: "From the Link"), items: rows), ItemSection(items: [search]),
            ])
            response.phase = .final
            respond(response)
        }
    }

    // MARK: The menu

    /// Recent searches, then YouTube Music's (the typed part bold), then its top hits.
    private static func response(typed: String, recent: [String], queries: [String] = [],
                                 hits: [(ShelfItem, NSImage?)] = []) -> ItemResponse {
        var sections: [ItemSection] = []
        if !recent.isEmpty {
            sections.append(ItemSection(title: String(localized: "Recent"), items: recent.map { query in
                var row = Item(representedValue: .search(query), title: query)
                row.image = NSImage(systemSymbolName: "clock", accessibilityDescription: nil)
                return row
            }))
        }
        let fresh = queries.filter { query in !recent.contains { $0.caseInsensitiveCompare(query) == .orderedSame } }
        if !fresh.isEmpty {
            sections.append(ItemSection(items: fresh.map { query in
                var row = Item(representedValue: .search(query), attributedTitle: title(query, bold: typed))
                row.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
                return row
            }))
        }
        let hitRows = hits.map { hit, art in
            var row = Item(representedValue: .hit(hit), attributedTitle: title(hit.title, weight: .semibold))
            row.secondaryTitle = kind(of: hit)
            row.image = art
            return row
        }
        if !hitRows.isEmpty { sections.append(ItemSection(items: hitRows)) }
        var response = ItemResponse(itemSections: sections)
        response.phase = .final
        return response
    }

    /// In the system font (an attributed title without one falls back to Helvetica), `bold` in bold.
    /// Built as an `NSAttributedString`: `AttributedString`'s AppKit font attribute isn't `Sendable`.
    private static func title(_ text: String, weight: NSFont.Weight = .regular, bold: String = "") -> AttributedString {
        let size = NSFont.systemFontSize
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        let title = NSMutableAttributedString(string: text, attributes: [.font: font])
        let range = (text as NSString).range(of: bold, options: [.caseInsensitive, .diacriticInsensitive])
        if range.length > 0 { title.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: size), range: range) }
        return AttributedString(title)
    }

    /// "Artist", "Album • Marsh • 2023", "Song • Marshmello".
    private static func kind(of hit: ShelfItem) -> String {
        switch hit {
        case .artist: String(localized: "Artist")
        case .track(let track):
            [track.isVideo ? String(localized: "Video") : String(localized: "Song"), hit.subtitle]
                .filter { !$0.isEmpty }.joined(separator: " • ")
        default: hit.subtitle
        }
    }

    /// The hits' pictures at 32 points: round for an artist, else a rounded square (a video's
    /// middle). Nil where one doesn't load.
    private static func art(for hits: [ShelfItem]) async -> [NSImage?] {
        var data = [Data?](repeating: nil, count: hits.count)
        await withTaskGroup(of: (Int, Data?).self) { group in
            for (index, hit) in hits.enumerated() {
                guard let url = hit.thumbnails.url(atLeast: 64)?.unboxed else { continue }
                group.addTask { (index, try? await URLSession.shared.data(from: url).0) }
            }
            for await (index, picture) in group { data[index] = picture }
        }
        return zip(hits, data).map { hit, data in
            guard let data, let image = NSImage(data: data) else { return nil }
            let round = hit.isArtist
            return NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
                (round ? NSBezierPath(ovalIn: rect) : NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)).addClip()
                let side = min(image.size.width, image.size.height)
                image.draw(in: rect, from: NSRect(x: (image.size.width - side) / 2, y: (image.size.height - side) / 2,
                                                  width: side, height: side),
                           operation: .sourceOver, fraction: 1)
                return true
            }
        }
    }
}
