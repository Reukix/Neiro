import Foundation
import Network
import Testing
@testable import Neiro

/// Discord Rich Presence, offline: the frame codec, the activity JSON, the update rules, and the
/// IPC against a stand-in Discord on a scratch socket (never the real one).
struct DiscordTests {
    static let song = QueueItem(videoID: "dQw4w9WgXcQ", title: "Never Gonna Give You Up", artist: "Rick Astley",
                                album: "Whenever You Need Somebody",
                                artworkURL: URL(string: "https://lh3.googleusercontent.com/abc=w120-h120-l90-rj"),
                                duration: 213)
    static let now = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: Frames

    @Test func encodesTheHeaderLittleEndian() {
        let json = Data(#"{"v":1,"client_id":"123456789012345678"}"#.utf8)   // 40 bytes
        let bytes = DiscordFrame(opcode: .handshake, payload: json).encoded
        #expect(Array(bytes.prefix(8)) == [0, 0, 0, 0, 40, 0, 0, 0])
        #expect(bytes.dropFirst(8) == json)
        #expect(Array(DiscordFrame(opcode: .pong, payload: Data()).encoded) == [4, 0, 0, 0, 0, 0, 0, 0])
    }

    @Test func decodesFramesThatArriveInPieces() throws {
        let first = DiscordFrame(opcode: .frame, payload: Data(#"{"evt":"READY"}"#.utf8))
        let second = DiscordFrame(opcode: .ping, payload: Data(#"{"n":1}"#.utf8))
        let stream = first.encoded + second.encoded
        // Cut mid-header, mid-payload, and across the boundary between the two.
        var buffer = Data(), frames: [DiscordFrame] = [], fed = 0
        for cut in [3, 9, first.encoded.count + 2, stream.count] {
            buffer.append(stream[fed ..< cut])
            fed = cut
            while let frame = try DiscordFrame.next(from: &buffer) { frames.append(frame) }
            if cut == 9 { #expect(frames.isEmpty, "a header and a byte isn't a frame") }
        }
        #expect(frames == [first, second])
        #expect(buffer.isEmpty)
        #expect(first["evt"] as? String == "READY")

        var garbage = Data([9, 0, 0, 0, 0, 0, 0, 0])
        #expect(throws: DiscordFrame.Corrupt.self) { try DiscordFrame.next(from: &garbage) }
    }

    // MARK: Activity

    @Test func aPlayingSongShowsTitleArtistCoverAndALink() throws {
        let activity = DiscordActivity(song: Self.song, isPlaying: true, position: 30, duration: 213, now: Self.now)
        let json = try Self.json(DiscordActivity.command(activity, pid: 42, nonce: UUID()))
        #expect(json["cmd"] as? String == "SET_ACTIVITY")
        #expect(json["nonce"] is String)
        let args = try #require(json["args"] as? [String: Any])
        #expect(args["pid"] as? Int == 42)
        let sent = try #require(args["activity"] as? [String: Any])
        #expect(sent["type"] as? Int == 2)
        #expect(sent["status_display_type"] as? Int == 2)
        #expect(sent["details"] as? String == "Never Gonna Give You Up")
        #expect(sent["state"] as? String == "Rick Astley")
        let assets = try #require(sent["assets"] as? [String: String])
        #expect(assets == ["large_image": "https://lh3.googleusercontent.com/abc=w512-h512-l90-rj",
                           "large_text": "Whenever You Need Somebody",
                           "small_image": "https://neiro.dev/icon.png", "small_text": "Neiro"])
        let buttons = try #require(sent["buttons"] as? [[String: String]])
        #expect(buttons == [["label": "Listen on YouTube Music", "url": "https://music.youtube.com/watch?v=dQw4w9WgXcQ"]])
        let allowed: Set = ["type", "status_display_type", "details", "state", "timestamps", "assets", "buttons"]
        #expect(Set(sent.keys).isSubset(of: allowed), "nothing but the song goes to Discord")
    }

    @Test func withoutACoverTheIconIsTheLargeImage() {
        var song = Self.song
        song.artworkURL = nil
        song.album = nil
        let assets = DiscordActivity(song: song, isPlaying: true, position: 0, duration: 0, now: Self.now)?.assets
        #expect(assets == DiscordActivity.Assets(largeImage: "https://neiro.dev/icon.png"))
    }

    @Test func pausedOrNothingPlayingClearsTheActivity() throws {
        #expect(DiscordActivity(song: Self.song, isPlaying: false, position: 30, duration: 213) == nil)
        #expect(DiscordActivity(song: nil, isPlaying: true, position: 0, duration: 0) == nil)
        let args = try #require(Self.json(DiscordActivity.command(nil, pid: 42, nonce: UUID()))["args"] as? [String: Any])
        #expect(args["activity"] is NSNull, "null, not left out")
    }

    @Test func shortAndLongTextIsFittedToDiscordsLimits() {
        var song = Self.song
        song.title = "X"
        song.artist = String(repeating: "a", count: 300)
        let activity = DiscordActivity(song: song, isPlaying: true, position: 0, duration: 0, now: Self.now)
        #expect(activity?.details.utf16.count == 2)
        #expect(activity?.state.utf16.count == 128)
    }

    @Test func timestampsComeFromPositionAndDuration() {
        let ms: Int64 = 1_700_000_000_000
        let playing = DiscordActivity(song: Self.song, isPlaying: true, position: 30, duration: 200, now: Self.now)
        #expect(playing?.timestamps == .init(start: ms - 30_000, end: ms + 170_000))
        let loading = DiscordActivity(song: Self.song, isPlaying: true, position: 0, duration: 0, now: Self.now)
        #expect(loading?.timestamps == .init(start: ms, end: ms + 213_000), "the queue's duration until the player knows")
        var live = Self.song
        live.duration = nil
        #expect(DiscordActivity(song: live, isPlaying: true, position: 5, duration: 0, now: Self.now)?.timestamps
                == .init(start: ms - 5000, end: nil))
    }

    // MARK: Updates

    @Test func onlySongChangesPlayPauseAndSeeksAreWorthSending() {
        func activity(_ song: QueueItem = Self.song, at position: Double, after seconds: Double = 0,
                      playing: Bool = true) -> DiscordActivity? {
            DiscordActivity(song: song, isPlaying: playing, position: position, duration: 213,
                            now: Self.now.addingTimeInterval(seconds))
        }
        let shown = activity(at: 10)
        #expect(!DiscordActivity.needsUpdate(from: shown, to: activity(at: 10.1, after: 0.1)), "a tick")
        #expect(!DiscordActivity.needsUpdate(from: shown, to: activity(at: 70, after: 61)), "a minute of ticks")
        #expect(!DiscordActivity.needsUpdate(from: shown, to: activity(at: 11.5, after: 0)), "a small wobble")
        #expect(DiscordActivity.needsUpdate(from: shown, to: activity(at: 90, after: 1)), "a seek")
        #expect(DiscordActivity.needsUpdate(from: shown, to: activity(at: 10, playing: false)), "pause")
        #expect(DiscordActivity.needsUpdate(from: nil, to: shown), "play")
        var next = Self.song
        next.videoID = "next"
        next.title = "Together Forever"
        #expect(DiscordActivity.needsUpdate(from: shown, to: activity(next, at: 0)), "the next song")
        #expect(!DiscordActivity.needsUpdate(from: nil, to: nil))
    }

    @Test func holdsTheSixthUpdateUntilTwentySecondsAfterTheFirst() {
        let sends = (0..<5).map { Self.now.addingTimeInterval(Double($0)) }   // 5 sends, a second apart
        #expect(DiscordPresence.delay(after: Array(sends.prefix(4)), now: Self.now.addingTimeInterval(4)) == 0)
        #expect(DiscordPresence.delay(after: sends, now: Self.now.addingTimeInterval(5)) == 15)
        #expect(DiscordPresence.delay(after: sends, now: Self.now.addingTimeInterval(19.5)) == 0.5)
        #expect(DiscordPresence.delay(after: sends, now: Self.now.addingTimeInterval(21)) == 0)
    }

    // MARK: IPC

    @Test(.timeLimit(.minutes(1)))
    func handshakesAnswersPingsAndHearsTheReasonItWasClosed() async throws {
        let path = NSTemporaryDirectory() + "neiro-test-\(UUID().uuidString.prefix(8))"
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .unix(path: path)
        let listener = try NWListener(using: parameters)
        defer {
            listener.cancel()
            try? FileManager.default.removeItem(atPath: path)
        }
        let (heard, hear) = AsyncStream.makeStream(of: DiscordFrame.self)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            let say = { (opcode: DiscordFrame.Opcode, json: String) in
                connection.send(content: DiscordFrame(opcode: opcode, payload: Data(json.utf8)).encoded,
                                completion: .contentProcessed { _ in })
            }
            _ = Task {
                var buffer = Data()
                hear.yield(try await Self.frame(from: connection, &buffer))   // the handshake
                say(.frame, #"{"cmd":"DISPATCH","evt":"READY","data":{"v":1}}"#)
                say(.ping, #"{"n":7}"#)
                for _ in 0..<2 { hear.yield(try await Self.frame(from: connection, &buffer)) }   // pong, activity
                say(.close, #"{"code":4000,"message":"Invalid Client ID"}"#)
            }
        }
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { state in
                guard case .ready = state else { return }
                listener.stateUpdateHandler = nil
                ready.resume()
            }
            listener.start(queue: .global())
        }

        let ipc = try await DiscordIPC.connect(clientID: "1579255514687348858", paths: [path + "-gone", path])
        ipc.send(.frame, DiscordActivity.command(nil))
        let closed = await #expect(throws: DiscordIPC.Closed.self) { _ = try await ipc.receive() }
        #expect(closed?.errorDescription == "Invalid Client ID")

        var frames: [DiscordFrame] = []
        for await frame in heard {
            frames.append(frame)
            if frames.count == 3 { break }
        }
        #expect(frames.first?.opcode == .handshake)
        #expect(frames.first?["client_id"] as? String == "1579255514687348858")
        #expect(frames.first?["v"] as? Int == 1)
        #expect(frames.contains(DiscordFrame(opcode: .pong, payload: Data(#"{"n":7}"#.utf8))), "the ping's own payload")
        #expect(frames.contains { $0.opcode == .frame && $0["cmd"] as? String == "SET_ACTIVITY" })
    }

    /// Reads one whole frame, as Discord would.
    private static func frame(from connection: NWConnection, _ buffer: inout Data) async throws -> DiscordFrame {
        while true {
            if let frame = try DiscordFrame.next(from: &buffer) { return frame }
            buffer.append(try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, _, error in
                    if let data, !data.isEmpty { continuation.resume(returning: data) }
                    else { continuation.resume(throwing: error ?? CancellationError()) }
                }
            })
        }
    }

    private static func json(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
