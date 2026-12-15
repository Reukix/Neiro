#if DEBUG
import AppKit

/// Debug builds: what happened in the app, moment by moment, for the dev harness to line up with a hang: input
/// (clicks with what's under the pointer, scrolling, shortcut keys; typing only as "typing", never what), and
/// what's on screen (page, search, Now Playing, Up Next). A ring of the last 300, safe from any thread.
final class DevTrace: @unchecked Sendable {
    struct Event: Sendable {
        let at: Date
        let text: String
    }

    static let shared = DevTrace()
    private let lock = NSLock()
    private var events: [Event] = []
    private var monitor: Any?
    private var lastScroll = Date.distantPast, lastTyping = Date.distantPast

    static func note(_ text: String) { shared.add(text) }

    func add(_ text: String) {
        lock.withLock {
            events.append(Event(at: .now, text: text))
            if events.count > 300 { events.removeFirst(events.count - 300) }
        }
    }

    /// Newest last.
    func recent(_ count: Int) -> [Event] { lock.withLock { Array(events.suffix(count)) } }

    func between(_ start: Date, _ end: Date) -> [Event] {
        lock.withLock { events.filter { $0.at >= start && $0.at <= end } }
    }

    /// Hears the app's input as it arrives, before any view does.
    @MainActor func start() {
        guard monitor == nil else { return }
        let kinds: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel,
                                            .keyDown]
        monitor = NSEvent.addLocalMonitorForEvents(matching: kinds) { [weak self] event in
            self?.record(event)
            return event
        }
    }

    @MainActor private func record(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            let button = event.type == .rightMouseDown ? "right-click" : "click"
            let count = event.clickCount > 1 ? " ×\(event.clickCount)" : ""
            let target = Self.target(of: event), window = Self.window(event.window)
            add("\(button)\(count)\(Self.modifiers(event)) at \(target) in \(window)")
            // Where keyboard focus went: once the click is handled, and once a page it opened has settled.
            Task { @MainActor [weak self, weak clicked = event.window] in
                for pause in [0.1, 0.6] {
                    try? await Task.sleep(for: .seconds(pause))
                    self?.add("focus \(Self.focus(in: clicked))")
                }
            }
        case .scrollWheel:
            // A gesture says when it begins; a wheel doesn't, so once a second while it turns.
            if event.phase == .began || (event.phase.isEmpty && event.momentumPhase.isEmpty
                                         && Date.now.timeIntervalSince(lastScroll) > 1) {
                lastScroll = .now
                add("scroll in \(Self.window(event.window))")
            }
        case .keyDown:
            if let key = Self.key(event) {
                add("key \(key)")
            } else if Date.now.timeIntervalSince(lastTyping) > 1 {
                lastTyping = .now
                add("typing in \(Self.window(event.window))")
            }
        default:
            break
        }
    }

    /// Where in its window, from the top left: an accessibility hit-test would name what's there, but it turns
    /// on SwiftUI's accessibility tree, which then slows every update (and only said "Group").
    @MainActor private static func target(of event: NSEvent) -> String {
        let height = event.window?.contentView?.bounds.height ?? 0
        return "(\(Int(event.locationInWindow.x)), \(Int(height - event.locationInWindow.y)))"
    }

    @MainActor private static func window(_ window: NSWindow?) -> String {
        guard let window else { return "no window" }
        if window is NSPanel || window.className.contains("Popover") { return "a \(window.className)" }
        let id = window.identifier?.rawValue ?? ""
        return id.isEmpty ? (window.title.isEmpty ? window.className : window.title) : id
    }

    /// A window's first responder and where it sits, from the window's bottom left: where keyboard focus, and
    /// its ring, is. SwiftUI's own focus shows as the window's hosting view.
    @MainActor static func focus(in window: NSWindow?) -> String {
        guard let responder = window?.firstResponder else { return "none" }
        let view = responder as? NSView
        let place = view.map { " at \($0.convert($0.bounds, to: nil).integral)" } ?? ""
        return "\(type(of: responder))".prefix(40) + place
    }

    /// A shortcut or a key that does something (Return, Escape, arrows…); nil for typing.
    private static func key(_ event: NSEvent) -> String? {
        let named: [UInt16: String] = [36: "Return", 53: "Escape", 51: "Delete", 117: "Forward Delete", 48: "Tab",
                                       49: "Space", 123: "←", 124: "→", 125: "↓", 126: "↑", 116: "Page Up",
                                       121: "Page Down", 115: "Home", 119: "End"]
        let flags = event.modifierFlags.intersection([.command, .control, .option])
        if let name = named[event.keyCode] { return modifiers(event) + name }
        guard !flags.isEmpty else { return nil }
        return modifiers(event) + (event.charactersIgnoringModifiers?.uppercased() ?? "#\(event.keyCode)")
    }

    private static func modifiers(_ event: NSEvent) -> String {
        let flags = event.modifierFlags
        return (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "")
    }
}
#endif
