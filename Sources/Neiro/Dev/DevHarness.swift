import AppKit
import Foundation
import YTMKit

/// A line for the diagnostic log (Settings › Advanced), which only gets it handed over; in debug builds, for the dev
/// harness's log too.
@MainActor func devLog(_ line: @autoclosure () -> String) {
    let text = line()
    DiagnosticLog.shared.write(text)
    #if DEBUG
    DevTrace.note(text)
    let entry = "\(Date.now.formatted(.dateTime.hour().minute().second())) \(text)"
    DevHarness.log.append(entry)
    if DevHarness.log.count > 300 { DevHarness.log.removeFirst(DevHarness.log.count - 300) }
    DevHarness.logFile?.write(Data((entry + "\n").utf8))
    #endif
}

extension ResolvedStream {
    /// "itag 140 · 128 kbps · playlist of 712 segments", for the log.
    var summary: String {
        let itag = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "itag" }?.value
        let segments = playlist.map { $0.components(separatedBy: "#EXTINF").count - 1 }
        let how = isHLS ? "YouTube HLS" : segments.map { "playlist of \($0) segments" } ?? "whole file"
        return [itag.map { "itag \($0)" }, bitrate.map { "\($0 / 1000) kbps" }, how].compactMap(\.self)
            .joined(separator: " · ")
    }
}

#if DEBUG
import Network

/// Debug builds only: an MCP server on 127.0.0.1 that lets Claude Code look at and drive the
/// running app (`.mcp.json` registers it as `neiro-dev`). Streamable HTTP with plain JSON answers.
@MainActor
final class DevHarness {
    static let port: NWEndpoint.Port = 47811
    static var log: [String] = []
    /// The log on disk too, unbuffered, so the lines just before a crash are still there:
    /// ~/Library/Logs/neiro-dev.log, started afresh each launch.
    static let logFile: FileHandle? = {
        let url = URL.libraryDirectory.appending(path: "Logs/neiro-dev.log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return try? FileHandle(forWritingTo: url)
    }()
    private static var running: DevHarness?

    private let player: Player
    private let account: Account
    private let listener: NWListener

    static func start(player: Player, account: Account) {
        guard running == nil else { return }
        do {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
            running = DevHarness(player: player, account: account, listener: try NWListener(using: parameters))
            DevTrace.shared.start()
        } catch {
            devLog("dev harness: \(error)")
        }
    }

    private init(player: Player, account: Account, listener: NWListener) {
        self.player = player
        self.account = account
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                connection.start(queue: .main)
                self?.receive(connection, Data())
            }
        }
        listener.start(queue: .main)
        devLog("dev harness on http://127.0.0.1:\(Self.port)/mcp")
    }

    // MARK: HTTP

    private func receive(_ connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                let buffer = buffer + (data ?? Data())
                if let request = Request(buffer) {
                    Task { await self?.respond(to: request, on: connection) }
                } else if done || error != nil || buffer.count > 1 << 20 {
                    connection.cancel()
                } else {
                    self?.receive(connection, buffer)
                }
            }
        }
    }

    private func respond(to request: Request, on connection: NWConnection) async {
        var status = "200 OK", body: Data?
        if request.headers["origin"] != nil {
            status = "403 Forbidden"   // a web page: browsers send Origin, MCP clients don't
        } else if request.method != "POST" {
            status = "405 Method Not Allowed"
        } else if let answer = await rpc(request.body) {
            body = answer
        } else {
            status = "202 Accepted"   // a notification
        }
        var head = "HTTP/1.1 \(status)\r\nContent-Length: \(body?.count ?? 0)\r\nConnection: close\r\n"
        if body != nil { head += "Content-Type: application/json\r\n" }
        connection.send(content: Data((head + "\r\n").utf8) + (body ?? Data()),
                        completion: .contentProcessed { _ in connection.cancel() })
    }

    private struct Request {
        let method: String
        let headers: [String: String]
        let body: Data

        /// Nil until the whole request has arrived.
        init?(_ data: Data) {
            guard let end = data.firstRange(of: Data("\r\n\r\n".utf8)),
                  let head = String(data: data[..<end.lowerBound], encoding: .utf8) else { return nil }
            let lines = head.components(separatedBy: "\r\n")
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[line[..<colon].lowercased()] = value
            }
            let body = data[end.upperBound...]
            guard body.count >= Int(headers["content-length"] ?? "0") ?? 0 else { return nil }
            self.method = lines.first?.components(separatedBy: " ").first ?? ""
            self.headers = headers
            self.body = Data(body)
        }
    }

    // MARK: JSON-RPC

    private func rpc(_ body: Data) async -> Data? {
        guard let message = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let method = message["method"] as? String else {
            return reply(nil, error: (-32700, "parse error"))
        }
        guard let id = message["id"] else { return nil }
        let params = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            return reply(id, result: [
                "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "neiro-dev", "version": "1"],
                "instructions": "The running Neiro app (debug build). app_state first; it includes the log.",
            ])
        case "ping":
            return reply(id, result: [String: Any]())
        case "tools/list":
            return reply(id, result: ["tools": Self.tools])
        case "tools/call":
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            do {
                let result = try await call(params["name"] as? String ?? "", arguments)
                return reply(id, result: ["content": [["type": "text", "text": Self.json(result)]]])
            } catch {
                return reply(id, result: ["content": [["type": "text", "text": "\(error)"]], "isError": true])
            }
        default:
            return reply(id, error: (-32601, "no method \(method)"))
        }
    }

    private func reply(_ id: Any?, result: Any? = nil, error: (Int, String)? = nil) -> Data {
        var message: [String: Any] = ["jsonrpc": "2.0", "id": id ?? NSNull()]
        if let error { message["error"] = ["code": error.0, "message": error.1] } else { message["result"] = result }
        guard JSONSerialization.isValidJSONObject(message) else {
            return reply(id, error: (-32603, "unwritable result"))
        }
        return (try? JSONSerialization.data(withJSONObject: message)) ?? Data()
    }

    /// JSONSerialization raises (and AppKit quietly swallows) on anything it can't write, so check first.
    private static func json(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value) else { return "\(value)" }
        let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "\(value)"
    }
}

// MARK: Tools

extension DevHarness {
    private static let tools: [[String: Any]] = [
        tool("app_state", "Player (queue, position, fade, decks), account, crossfade settings, the app's log.", [:]),
        tool("search", "Search YouTube Music as the app does.", [
            "query": ["type": "string"],
            "filter": ["type": "string", "enum": SearchFilter.allCases.map(\.rawValue)],
        ], required: ["query"]),
        tool("home", "Home's shelves as the app gets them: each item's kind, title and cover (host, size).", [:]),
        tool("play", "Replace the queue and play: a videoID, or the first song a search finds "
             + "(all: every song it finds).", [
            "videoID": ["type": "string"], "query": ["type": "string"], "all": ["type": "boolean"],
        ]),
        tool("control", "Transport: toggle, next, previous, seek (with seconds), or volume (with level, 0–1).", [
            "action": ["type": "string", "enum": ["toggle", "next", "previous", "seek", "volume"]],
            "seconds": ["type": "number"], "level": ["type": "number"],
        ], required: ["action"]),
        tool("raw", "A browse response as YouTube Music sends it, signed in as the app is: a page (browseID, params) "
             + "or a continuation; or another InnerTube endpoint's, empty body (endpoint: account/accounts_list). "
             + "Account names and handles come back as \"Account Name\"/\"@account\".", [
            "browseID": ["type": "string"], "params": ["type": "string"], "continuation": ["type": "string"],
            "endpoint": ["type": "string"],
        ]),
        tool("ui", "Show a page, open or close Up Next and Now Playing, as clicking them would; or put the main window "
             + "in or out of full screen; or open Settings on a pane.", [
            "page": ["type": "string",
                     "description": "home, explore, liked, albums, artists, history, downloads, search, or an album "
                        + "(MPREb_…), playlist (VL…), podcast (MPSP…) or artist (UC…) id"],
            "upNext": ["type": "boolean"], "nowPlaying": ["type": "boolean"],
            "query": ["type": "string", "description": "Search for this, as typing it in the search field and Return"],
            "zoom": ["type": "boolean", "description": "Zoom the main window as its green button does, or back"],
            "tab": ["type": "string", "enum": ["upNext", "lyrics", "related"], "description": "Now Playing's panel"],
            "menuBar": ["type": "boolean", "description": "Click the menu bar item: opens or closes its panel"],
            "fullScreen": ["type": "boolean", "description": "The main window in full screen, or not"],
            "settings": ["type": "string",
                         "enum": ["general", "appearance", "playback", "sound", "lyrics", "downloads", "account",
                                  "advanced"],
                         "description": "Open Settings on this pane"],
            "account": ["type": "integer",
                        "description": "Switch to the account menu's row: 0 the first account, then its brand "
                            + "channels, then the next account's"],
        ]),
    ]

    /// Clicks Neiro's menu bar item in code, so its panel opens (or closes) without moving the pointer.
    /// The app has to be active first, or the panel closes as it opens.
    private static func clickStatusItem() {
        func button(in view: NSView) -> NSStatusBarButton? {
            view as? NSStatusBarButton ?? view.subviews.lazy.compactMap(button(in:)).first
        }
        NSApp.activate()
        NSApp.windows.lazy.compactMap(\.contentView).compactMap(button(in:)).first?.performClick(nil)
    }

    private static func tool(_ name: String, _ description: String, _ properties: [String: Any],
                             required: [String] = []) -> [String: Any] {
        ["name": name, "description": description,
         "inputSchema": ["type": "object", "properties": properties, "required": required]]
    }

    private func call(_ name: String, _ arguments: [String: Any]) async throws -> Any {
        switch name {
        case "app_state": return state()
        case "search": return try await search(arguments)
        case "home": return try await home()
        case "play": return try await play(arguments)
        case "ui": return ui(arguments)
        case "control": return try control(arguments)
        case "raw": return try await raw(arguments)
        default: throw DevError("no tool \(name)")
        }
    }

    private func search(_ arguments: [String: Any]) async throws -> Any {
        let filter = (arguments["filter"] as? String).flatMap(SearchFilter.init(rawValue:))
        let results = try await ytm.search(arguments["query"] as? String ?? "", filter: filter)
        return results.sections.map { section in
            ["title": section.title ?? "", "items": section.items.prefix(10).map(Self.describe)]
        }
    }

    private func home() async throws -> Any {
        // Titles and covers only: a playlist's subtitle can carry the account's name.
        return try await ytm.home().shelves.map { shelf in
            ["title": shelf.title ?? "", "items": shelf.items.prefix(8).map { item in
                let cover = item.thumbnails.last.map { "\($0.url.host ?? "") \($0.width)×\($0.height)" } ?? "none"
                return "\(Self.describe(item).prefix { $0 != ":" }): \(item.title) [\(cover)]"
            }] as [String: Any]
        }
    }

    private func play(_ arguments: [String: Any]) async throws -> Any {
        var items: [QueueItem]
        if let videoID = arguments["videoID"] as? String {
            items = [QueueItem(videoID: videoID, title: videoID, artist: "")]
        } else {
            let found = try await ytm.search(arguments["query"] as? String ?? "", filter: .songs)
            let tracks = found.sections.flatMap(\.items).compactMap(\.track)
            guard let first = tracks.first else { throw DevError("no song found") }
            items = (arguments["all"] as? Bool == true ? tracks : [first]).map(QueueItem.init)
        }
        player.play(items, from: arguments["query"] as? String)
        return "playing \(items[0].title), \(items.count) queued"
    }

    private func ui(_ arguments: [String: Any]) -> Any {
        if arguments["menuBar"] != nil { Self.clickStatusItem() }
        if arguments["zoom"] as? Bool == true,   // as the green button or a double-click on the title bar
           let main = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            main.zoom(nil)
        }
        if let full = arguments["fullScreen"] as? Bool,
           let main = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }),
           main.styleMask.contains(.fullScreen) != full {
            main.toggleFullScreen(nil)
        }
        if let pane = arguments["settings"] as? String {
            UserDefaults.standard.set(pane, forKey: "settingsTab")
            NSApp.activate()
            // Settings… in the app menu, as ⌘, would.
            if let menu = NSApp.mainMenu?.items.first?.submenu,
               let i = menu.items.firstIndex(where: { $0.keyEquivalent == "," }) {
                menu.performActionForItem(at: i)
            }
        }
        // The account menu's rows, in order: each account, then its brand channels.
        let identities = account.accounts.flatMap { saved in
            [Identity(account: saved.id)] + saved.channels.map { Identity(account: saved.id, pageID: $0.pageID) }
        }
        if let row = arguments["account"] as? Int, identities.indices.contains(row) {
            Task { await account.use(identities[row]) }
        }
        NotificationCenter.default.post(name: .devUI, object: nil, userInfo: arguments)
        return "ok"
    }

    private func control(_ arguments: [String: Any]) throws -> Any {
        switch arguments["action"] as? String {
        case "toggle": player.togglePlay()
        case "next": player.next()
        case "previous": player.previous()
        case "seek": player.seek(to: arguments["seconds"] as? Double ?? 0)
        case "volume": player.volume = Float(arguments["level"] as? Double ?? 1)
        default: throw DevError("unknown action")
        }
        return state()["player"] ?? [:]
    }

    private func raw(_ arguments: [String: Any]) async throws -> Any {
        let data = try await ytm.rawBrowse(arguments["browseID"] as? String, params: arguments["params"] as? String,
                                           continuation: arguments["continuation"] as? String,
                                           endpoint: arguments["endpoint"] as? String ?? "browse")
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        object["responseContext"] = nil   // visitor data and experiment flags: nothing a parser reads
        object["frameworkUpdates"] = nil
        let sorted = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        var text = String(bytes: sorted, encoding: .utf8) ?? ""
        // Never an account's own name: a library or playlist page can name its owner, the account list names them all.
        let saved = account.accounts
        let names = saved.flatMap { [$0.name] + $0.channels.map(\.name) } + [account.info?.name].compactMap(\.self)
        let handles = (saved.flatMap { [$0.handle] + $0.channels.map(\.handle) } + [account.info?.handle])
            .compactMap(\.self)
        for name in names where !name.isEmpty { text = text.replacing(name, with: "Account Name") }
        for handle in handles where !handle.isEmpty { text = text.replacing(handle, with: "@account") }
        return ["json": text]
    }

    private func state() -> [String: Any] {
        let settings = (try? JSONEncoder().encode(player.settings))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? [:]
        return [
            "player": [
                "index": player.index ?? NSNull(),
                "isPlaying": player.isPlaying,
                "position": player.position,
                "duration": player.duration,
                "volume": player.volume,
                "shuffle": player.isShuffled,
                "repeat": player.repeatMode.rawValue,
                "lastError": player.lastError ?? NSNull(),
                "fade": player.fade.map { ["to": $0.to, "length": $0.length] } ?? NSNull(),
                "queue": player.queue.enumerated().map { n, item in
                    "\(n == player.index ? "▶ " : "")\(item.title) — \(item.artist) [\(item.videoID)]"
                },
                "decks": player.decks.map { deck in
                    [
                        "timeControlStatus": deck.timeControlStatus.rawValue,
                        "waiting": deck.reasonForWaitingToPlay?.rawValue ?? NSNull(),
                        "volume": deck.volume,
                        "externalPlayback": deck.isExternalPlaybackActive,   // AirPlay; see Playback/AirPlay.swift
                        "item": deck.currentItem.map { item in
                            ["status": item.status.rawValue, "error": item.error.map { "\($0)" } ?? NSNull(),
                             "buffered": item.loadedTimeRanges.map { "\(Int($0.timeRangeValue.start.seconds))"
                                 + "+\(Int($0.timeRangeValue.duration.seconds))s" }] as [String: Any]
                        } ?? NSNull(),
                    ] as [String: Any]
                },
            ] as [String: Any],
            "crossfade": settings,
            // No name or handle: transcripts don't need who the user is.
            "account": ["signedIn": account.isSignedIn, "premium": account.info?.isPremium ?? NSNull(),
                        "accounts": account.accounts.count, "channels": account.accounts.map(\.channels.count),
                        "asBrandChannel": account.identity?.pageID != nil, "playlists": account.playlists.count,
                        "liked": account.liked?.count ?? NSNull(),
                        "problem": account.problem ?? NSNull()] as [String: Any],
            "log": Array(Self.log.suffix(60)),
            // The main thread blocked (HangWatch): when, how long, and its busiest path, innermost last.
            "hangs": HangWatch.shared.recent.suffix(6).map { hang in
                ["at": Self.time(hang.at), "seconds": (hang.seconds * 100).rounded() / 100,
                 "before": hang.before.map { "\(Self.time($0.at)) \($0.text)" }, "hot": hang.hot,
                 "stack": hang.stack] as [String: Any]
            },
            // Input and what's on screen (DevTrace), with the log's lines, newest last.
            "events": DevTrace.shared.recent(40).map { "\(Self.time($0.at)) \($0.text)" },
            // Each window's first responder and where it sits: where keyboard focus (and its ring) is.
            "focus": NSApp.windows.filter { $0.isVisible && !$0.className.contains("StatusBar") }.map { window in
                "\(window.identifier?.rawValue ?? window.title): \(DevTrace.focus(in: window))"
            },
        ]
    }

    /// "10:46:05.123", to line events up with hangs.
    private static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second().secondFraction(.fractional(3)))
    }

    private static func describe(_ item: ShelfItem) -> String {
        switch item {
        case .track(let t): "song: \(t.title) — \(t.artists.map(\.name).joined(separator: ", ")) [\(t.videoID)]"
        case .album(let a): "album: \(a.title) — \(a.subtitle) [\(a.browseID)]"
        case .playlist(let p): "playlist: \(p.title) — \(p.subtitle) [\(p.browseID)]"
        case .artist(let a): "artist: \(a.name) [\(a.browseID)]"
        case .button(let b): "button: \(b.title) [\(b.browseID)\(b.params.map { " " + $0 } ?? "")]"
        }
    }

    private struct DevError: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }
}

extension Notification.Name {
    /// The harness's `ui` tool: the main window shows what its userInfo asks for.
    static let devUI = Notification.Name("neiro.dev.ui")
}
#endif
