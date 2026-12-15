#if DEBUG
import SwiftUI

/// The dev harness's `ui` tool driving the main window (a page, Up Next, Now Playing, a search), and the
/// window's moves noted in its timeline. Apart from RootView's body, whose one long chain the CI compiler
/// couldn't type-check in time.
struct DevWindowHooks: ViewModifier {
    @Binding var selection: SidebarItem
    @Binding var showsUpNext: Bool
    @Binding var showsNowPlaying: Bool
    @Binding var query: String
    let submittedQuery: String
    let search: () -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .devUI)) { note in handle(note.userInfo ?? [:]) }
            .onChange(of: selection, initial: true) { DevTrace.note("page: \(selection)") }
            .onChange(of: submittedQuery) { DevTrace.note("search: \(submittedQuery)") }
            .onChange(of: showsNowPlaying) { DevTrace.note("Now Playing \(showsNowPlaying ? "opened" : "closed")") }
            .onChange(of: showsUpNext) { DevTrace.note("Up Next \(showsUpNext ? "opened" : "closed")") }
    }

    private func handle(_ ask: [AnyHashable: Any]) {
        switch ask["page"] as? String {
        case "home": selection = .home
        case "explore": selection = .explore
        case "liked": selection = .liked
        case "search": selection = .search
        case "history": selection = .history
        case "downloads": selection = .downloads
        case "albums": selection = .albums
        case "artists": selection = .artists
        case let id? where ["VL", "MPRE", "MPSP"].contains(where: id.hasPrefix): selection = .collection(id)
        case let id? where id.hasPrefix("UC"): selection = .artist(id)
        default: break
        }
        if let open = ask["upNext"] as? Bool { showsUpNext = open }
        if let open = ask["nowPlaying"] as? Bool { showsNowPlaying = open }
        if let tab = ask["tab"] as? String { UserDefaults.standard.set(tab, forKey: "nowPlayingTab") }
        if let typed = ask["query"] as? String {   // typed in the search field, then Return
            query = typed
            search()
        }
    }
}
#endif
