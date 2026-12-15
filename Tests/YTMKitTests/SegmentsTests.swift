import Foundation
import Testing
@testable import YTMKit

struct SegmentsTests {
    /// A version-0 `sidx`: timescale 44100, two subsegments (1000 bytes / 10 s, 2000 bytes / 5 s).
    static let sidx: Data = {
        func be(_ value: UInt64, _ count: Int) -> [UInt8] { (0..<count).reversed().map { UInt8(value >> (8 * $0) & 0xff) } }
        var body: [UInt8] = [0, 0, 0, 0] + be(1, 4) + be(44100, 4) + be(0, 4) + be(0, 4) + be(0, 2) + be(2, 2)
        body += be(1000, 4) + be(441_000, 4) + be(0x9000_0000, 4)
        body += be(2000, 4) + be(220_500, 4) + be(0x9000_0000, 4)
        return Data(be(UInt64(8 + body.count), 4) + Array("sidx".utf8) + body)
    }()

    @Test func readsSubsegmentsFromTheIndex() throws {
        // The box ends at byte 1222, so the first subsegment starts at 1223.
        let segments = try #require(YTMClient.segments(sidx: Self.sidx, endingAt: 1222))
        #expect(segments == [.init(offset: 1223, size: 1000, duration: 10), .init(offset: 2223, size: 2000, duration: 5)])

        let url = URL(string: "https://example.com/videoplayback?itag=140")!
        let playlist = YTMClient.playlist(url: url, initRange: 0...758, segments: segments)
        #expect(playlist.contains(#"#EXT-X-MAP:URI="https://example.com/videoplayback?itag=140",BYTERANGE="759@0""#))
        #expect(playlist.contains("#EXTINF:5.000,\n#EXT-X-BYTERANGE:2000@2223\nhttps://example.com/videoplayback?itag=140"))
        #expect(playlist.hasSuffix("#EXT-X-ENDLIST\n"))
    }

    /// Smart crossfade decodes a song's last 30 s (and the next one's first 10): the fewest whole
    /// segments that cover them.
    @Test func picksTheSegmentsAtEitherEnd() throws {
        let segments = [10.0, 10, 10, 8].enumerated().map { YTMClient.Segment(offset: Int64($0) * 100, size: 100, duration: $1) }
        let tail = try #require(YTMClient.pick(segments, seconds: 15, atEnd: true))
        #expect(tail.0 == Array(segments[2...]) && tail.startsAt == 20)
        let head = try #require(YTMClient.pick(segments, seconds: 10, atEnd: false))
        #expect(head.0 == [segments[0]] && head.startsAt == 0)
        let all = try #require(YTMClient.pick(segments, seconds: 99, atEnd: true))
        #expect(all.0 == segments && all.startsAt == 0)
        #expect(YTMClient.pick([], seconds: 30, atEnd: true) == nil)
    }

    /// A stream on air plays its HLS (its file is only the live edge), marked live: no length, no seeking.
    @Test func aLiveStreamPlaysItsHLSMarkedLive() async throws {
        let player = try JSON(data: Data(#"""
        {"videoDetails": {"isLive": true}, "streamingData": {"hlsManifestUrl": "https://manifest.googlevideo.com/live.m3u8",
         "adaptiveFormats": [{"itag": 140, "url": "https://rr1.googlevideo.com/edge", "mimeType": "audio/mp4"}]}}
        """#.utf8))
        let stream = try await YTMClient(timeZone: .gmt).stream(from: player, client: .webRemix)
        #expect(stream.isLive && stream.isHLS)
    }

    @Test func refusesWhatIsNotAnIndex() {
        #expect(YTMClient.segments(sidx: Data(repeating: 0, count: 64), endingAt: 63) == nil)
        #expect(YTMClient.segments(sidx: Self.sidx.prefix(40), endingAt: 39) == nil)   // cut short
    }
}
