import SwiftUI
import YTMKit

/// The sidebar's search field: an AppKit text field, for AppKit's own suggestions menu under it
/// (`NSTextSuggestionsDelegate`). Your recent searches, YouTube Music's completions with the typed
/// part bold, and its top hits with their pictures; for a pasted YouTube link, what it is and what it
/// offers. ↑↓ choose; Return runs the row chosen or, with none, searches for what's typed (plays or
/// opens a link); Escape closes the menu, then empties the field. SwiftUI's `textInputSuggestions`
/// only fills in text, so an artist couldn't open its page from it.
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    /// Changed to put the cursor in the field (⌘F).
    let focusRequest: Int
    /// Changed to empty the field, the cursor in it (its ⓧ).
    let clearRequest: Int
    /// Full results for `text`.
    let search: () -> Void
    /// A top hit chosen: a song plays, an artist or album opens.
    let open: (ShelfItem) -> Void
    /// A pasted link's row chosen, or Return on a link: what it does.
    let link: (LinkTarget, LinkAction) -> Void
    /// The account's recent searches, for the menu's Recent.
    let recent: RecentSearches

    func makeCoordinator() -> SearchSuggester { SearchSuggester() }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.placeholderString = String(localized: "Songs, albums, artists")
        field.setAccessibilityLabel(String(localized: "Search"))
        field.delegate = context.coordinator
        field.suggestionsDelegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(SearchSuggester.submit)
        // Return searches; a click elsewhere only leaves the field. Sent then too, an emptied field searched for
        // nothing, which YouTube Music refuses (HTTP 400).
        field.cell?.sendsActionOnEndEditing = false
        context.coordinator.focusRequest = focusRequest
        context.coordinator.clearRequest = clearRequest
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        // While it's being edited the field has the last word: it shows a highlighted row's text.
        if field.currentEditor() == nil, field.stringValue != text { field.stringValue = text }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            if let window = field.window {
                window.makeFirstResponder(field)
            } else {
                Task { @MainActor in field.window?.makeFirstResponder(field) }
            }
        }
        if context.coordinator.clearRequest != clearRequest {
            context.coordinator.clearRequest = clearRequest
            context.coordinator.clear(field)
            field.window?.makeFirstResponder(field)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 100, height: field.intrinsicContentSize.height)
    }
}
