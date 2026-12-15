import Foundation
import Network
import YTMKit

/// Plays Opus streams to AVPlayer as HLS from 127.0.0.1: each deck's playlist, its MP4 header, then its WebM
/// clusters remuxed into MP4 fragments as AVFoundation asks for them. AVFoundation takes a playlist from an
/// `AVAssetResourceLoader` (as `PlaylistLoader` does) but not its segments (-12881), so they come over HTTP,
/// from this Mac only, under a name made up for each song.
@MainActor final class OpusServer {
    static let shared = OpusServer()

    private var listener: NWListener?
    private var port: NWEndpoint.Port?
    private var waiting: [CheckedContinuation<Bool, Never>] = []
    /// What each deck plays, under its name: a deck's next song replaces it, and asks for the old one find nothing.
    private var decks: [Int: (name: String, stream: ResolvedStream)] = [:]
    /// A deck whose song googlevideo stopped giving: its player fetches the song again (`Player`).
    var refused: ((Int) -> Void)?
    /// Each song's segment failures already handled, by name and kind: AVPlayer asks again, and for several at once.
    private var failures: Set<String> = []

    /// Listens, if it isn't already; false where it can't, and AAC plays instead.
    func start() async -> Bool {
        if port != nil { return true }
        if listener == nil {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
            guard let listener = try? NWListener(using: parameters) else { return false }
            self.listener = listener
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    connection.start(queue: .main)
                    self?.receive(connection, Data())
                }
            }
            listener.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated { self?.changed(state) }
            }
            listener.start(queue: .main)
        }
        return await withCheckedContinuation { waiting.append($0) }
    }

    /// Where `deck` plays an Opus `stream` from; nil before `start()` has succeeded.
    func url(for stream: ResolvedStream, deck: Int) -> URL? {
        guard let port, stream.opusInitSegment != nil else { return nil }
        let name = UUID().uuidString
        decks[deck] = (name, stream)
        return URL(string: "http://127.0.0.1:\(port.rawValue)/\(name)/song.m3u8")
    }

    private func changed(_ state: NWListener.State) {
        switch state {
        case .ready:
            port = listener?.port
            finish(port != nil)
        case .failed, .cancelled:
            listener?.cancel()
            listener = nil
            port = nil
            finish(false)
        default: break
        }
    }

    private func finish(_ started: Bool) {
        let waiting = self.waiting
        self.waiting = []
        for continuation in waiting { continuation.resume(returning: started) }
    }

    // MARK: HTTP

    private func receive(_ connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                let buffer = buffer + (data ?? Data())
                if let end = buffer.firstRange(of: Data("\r\n\r\n".utf8)) {
                    let head = String(bytes: buffer[..<end.lowerBound], encoding: .utf8) ?? ""
                    // "\r\n" is one Character: the request line ends at the first newline.
                    Task { await self?.respond(to: String(head.prefix { !$0.isNewline }), on: connection) }
                } else if done || error != nil || buffer.count > 1 << 16 {
                    connection.cancel()
                } else {
                    self?.receive(connection, buffer)
                }
            }
        }
    }

    /// `GET /<name>/song.m3u8`, `/<name>/init.mp4` or `/<name>/<i>.m4s`.
    private func respond(to requestLine: String, on connection: NWConnection) async {
        let parts = requestLine.split(separator: " ")
        let path = parts.count == 3 && parts[0] == "GET" ? parts[1].split(separator: "/").map(String.init) : []
        let stream = path.count == 2 ? decks.values.first { $0.name == path[0] }?.stream : nil
        var body: Data?, type = "audio/mp4"
        switch (stream, path.last) {
        case (let stream?, "song.m3u8"):
            body = stream.playlist.map { Data($0.utf8) }
            type = "application/vnd.apple.mpegurl"
        case (let stream?, "init.mp4"):
            body = stream.opusInitSegment
        case (let stream?, let file?) where file.hasSuffix(".m4s"):
            if let i = Int(file.dropLast(4)) {
                do { body = try await ytm.opusFragment(of: stream, at: i) } catch {
                    await segmentFailed(path[0], segment: i, error)
                }
            }
        default: break
        }
        let status = body != nil ? "200 OK" : stream != nil ? "502 Bad Gateway" : "404 Not Found"
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body?.count ?? 0)\r\n"
            + "Connection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + (body ?? Data()),
                        completion: .contentProcessed { _ in connection.cancel() })
    }

    /// A segment of the song served as `name` that didn't come. googlevideo refusing it (an HTTP status) has
    /// `YTMClient` find a way round, then the song's deck fetch it again; no answer at all (offline) is left to
    /// AVPlayer, which waits and asks again.
    private func segmentFailed(_ name: String, segment: Int, _ error: any Error) async {
        let isRefusal = if case YTMError.http = error { true } else { false }
        guard failures.insert("\(name) \(isRefusal)").inserted else { return }
        devLog("opus: segment \(segment) didn't come: \(error.localizedDescription)")
        guard isRefusal else { return }
        await ytm.fileRefused()
        // Unless the deck has gone on to another song meanwhile.
        if let deck = decks.first(where: { $0.value.name == name })?.key { refused?(deck) }
    }
}
