import Foundation
import Network

/// A connection to the Discord app's local RPC socket. Network.framework does the I/O on its own
/// queue; the actor holds what has been read but not yet framed.
actor DiscordIPC {
    struct Closed: LocalizedError {
        var errorDescription: String?
    }

    private static let queue = DispatchQueue(label: "neiro.discord")
    private let connection: NWConnection
    private var buffer = Data()

    private init(_ connection: NWConnection) { self.connection = connection }

    /// Discord listens on the first free name of `discord-ipc-0` … `9`, in the first of these
    /// folders that's set (TMPDIR, on a Mac), else /tmp. Neiro isn't sandboxed, so its TMPDIR is
    /// the same per-user folder.
    static var paths: [String] {
        let environment = ProcessInfo.processInfo.environment
        let folder = ["XDG_RUNTIME_DIR", "TMPDIR", "TMP", "TEMP"].lazy.compactMap { environment[$0] }.first
        return (0..<10).map { ((folder ?? "/tmp") as NSString).appendingPathComponent("discord-ipc-\($0)") }
    }

    /// Connects to the first socket that answers and introduces Neiro, waiting for READY. Throws when
    /// Discord isn't running (no socket, or a stale one) or turns the handshake down.
    static func connect(clientID: String, paths: [String] = paths) async throws -> DiscordIPC {
        var failure: any Error = Closed(errorDescription: "Discord isn't running")
        for path in paths {
            guard let connection = try? await open(path) else { continue }
            let ipc = DiscordIPC(connection)
            ipc.send(.handshake, Data(#"{"v":1,"client_id":"\#(clientID)"}"#.utf8))
            do {
                if try await ipc.receive()["evt"] as? String == "READY" { return ipc }
                failure = Closed(errorDescription: "Discord didn't say READY")
            } catch {
                failure = error   // an unknown client ID, say: Discord sends CLOSE with the reason
            }
            ipc.close()
        }
        throw failure
    }

    /// Writes a frame; queued in call order. A failed write shows up as the read side closing.
    nonisolated func send(_ opcode: DiscordFrame.Opcode, _ payload: Data) {
        let frame = DiscordFrame(opcode: opcode, payload: payload)
        connection.send(content: frame.encoded, completion: .contentProcessed { _ in })
    }

    /// Discord drops the app's activity when its socket closes.
    nonisolated func close() { connection.cancel() }

    /// The next FRAME from Discord, answering its pings on the way. Throws once Discord closes the
    /// connection (with its reason) or goes away.
    func receive() async throws -> DiscordFrame {
        while true {
            guard let frame = try DiscordFrame.next(from: &buffer) else {
                buffer.append(try await read())
                continue
            }
            switch frame.opcode {
            case .frame: return frame
            case .ping: send(.pong, frame.payload)
            case .close: throw Closed(errorDescription: frame["message"] as? String ?? "Discord closed the connection")
            case .handshake, .pong: break
            }
        }
    }

    private func read() async throws -> Data {
        let connection = connection
        return try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 << 10) { data, _, _, error in
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? Closed(errorDescription: "Discord quit"))
                }
            }
        }
    }

    private static func open(_ path: String) async throws -> NWConnection {
        let connection = NWConnection(to: .unix(path: path), using: .tcp)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.stateUpdateHandler = nil
                    continuation.resume()
                // No socket (ENOENT) or one a crashed Discord left behind (ECONNREFUSED): Network
                // would wait for it indefinitely.
                case .waiting(let error), .failed(let error):
                    connection.stateUpdateHandler = nil
                    connection.cancel()
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
        return connection
    }
}
