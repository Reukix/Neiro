import Foundation
import Network
import YTMKit

/// Loopback (`127.0.0.1`) HTTP server streaming Opus (itag 251) WebM clusters remuxed on the fly into
/// fMP4 HLS segments for `AVPlayer`. Automatically handles googlevideo segment refusals via `YTMClient`.
@MainActor
final class OpusServer {
    private let ytm: YTMClient
    private var listener: NWListener?
    private var port: NWEndpoint.Port?
    private(set) var isReady = false
    private var waiting: [CheckedContinuation<Bool, Never>] = []
    private var decks: [Int: (name: String, stream: ResolvedStream)] = [:]
    private var failures: Set<String> = []

    var onDeckRefused: ((Int) -> Void)?

    init(ytm: YTMClient) {
        self.ytm = ytm
    }

    func start() async -> Bool {
        if isReady, port != nil { return true }
        if let existing = listener, waiting.isEmpty {
            existing.stateUpdateHandler = nil
            existing.cancel()
            listener = nil
            port = nil
            isReady = false
        }
        if listener == nil {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
            guard let newListener = try? NWListener(using: params) else { return false }
            self.listener = newListener
            newListener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    connection.start(queue: .main)
                    self?.receive(connection, Data())
                }
            }
            newListener.stateUpdateHandler = { [weak self, weak newListener] state in
                MainActor.assumeIsolated {
                    guard let self, let newListener else { return }
                    self.handleState(state, from: newListener)
                }
            }
            newListener.start(queue: .main)
        }
        return await withCheckedContinuation { waiting.append($0) }
    }

    func url(for stream: ResolvedStream, deck: Int) -> URL? {
        guard isReady, let port, stream.opusInitSegment != nil else { return nil }
        let name = UUID().uuidString
        decks[deck] = (name, stream)
        return URL(string: "http://127.0.0.1:\(port.rawValue)/\(name)/song.m3u8")
    }

    private func handleState(_ state: NWListener.State, from source: NWListener) {
        guard listener === source else { return }
        switch state {
        case .ready:
            port = source.port
            isReady = port != nil
            finishWaiting(isReady)
        case .waiting, .failed, .cancelled:
            source.stateUpdateHandler = nil
            source.cancel()
            listener = nil
            port = nil
            isReady = false
            finishWaiting(false)
        default:
            break
        }
    }

    private func finishWaiting(_ started: Bool) {
        let pending = waiting
        waiting = []
        for continuation in pending {
            continuation.resume(returning: started)
        }
    }

    private func receive(_ connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                let next = buffer + (data ?? Data())
                if let end = next.firstRange(of: Data("\r\n\r\n".utf8)) {
                    let head = String(bytes: next[..<end.lowerBound], encoding: .utf8) ?? ""
                    let requestLine = String(head.prefix { !$0.isNewline })
                    Task { await self?.respond(to: requestLine, on: connection) }
                } else if done || error != nil || next.count > 1 << 16 {
                    connection.cancel()
                } else {
                    self?.receive(connection, next)
                }
            }
        }
    }

    private func respond(to requestLine: String, on connection: NWConnection) async {
        let parts = requestLine.split(separator: " ")
        let path = parts.count == 3 && parts[0] == "GET" ? parts[1].split(separator: "/").map(String.init) : []
        let stream = path.count == 2 ? decks.values.first { $0.name == path[0] }?.stream : nil
        var body: Data?
        var mimeType = "audio/mp4"

        switch (stream, path.last) {
        case (let stream?, "song.m3u8"):
            body = stream.playlist.map { Data($0.utf8) }
            mimeType = "application/vnd.apple.mpegurl"
        case (let stream?, "init.mp4"):
            body = stream.opusInitSegment
        case (let stream?, let file?) where file.hasSuffix(".m4s"):
            if let index = Int(file.dropLast(4)) {
                do {
                    body = try await ytm.opusFragment(of: stream, at: index)
                } catch {
                    await segmentFailed(path[0], error: error)
                }
            }
        default:
            break
        }

        let status = body != nil ? "200 OK" : stream != nil ? "502 Bad Gateway" : "404 Not Found"
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(mimeType)\r\nContent-Length: \(body?.count ?? 0)\r\n"
            + "Connection: close\r\n\r\n"
        Self.sendAndClose(Data(header.utf8) + (body ?? Data()), on: connection)
    }

    nonisolated private static func sendAndClose(_ payload: Data, on connection: NWConnection) {
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func segmentFailed(_ name: String, error: any Error) async {
        let isRefusal = if case YTMError.http = error { true } else { false }
        guard failures.insert("\(name):\(isRefusal)").inserted else { return }
        guard isRefusal else { return }
        await ytm.fileRefused()
        if let deck = decks.first(where: { $0.value.name == name })?.key {
            onDeckRefused?(deck)
        }
    }
}
