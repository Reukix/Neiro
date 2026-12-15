import AVFoundation
import Foundation
import Testing
@testable import YTMKit

/// Opus (itag 251) from WebM into the fragmented MP4 AVFoundation plays. `opus_251_head.webm` is a real
/// itag 251 file's header and index (no audio: its first cluster starts at byte 630, of 3,433,755);
/// `opus_sine.webm` is two seconds of a 440 Hz tone, made with ffmpeg (`-c:a libopus -b:a 24k
/// -cluster_time_limit 1000 -cues_to_front 1`), whole.
struct OpusRemuxTests {
    func webm(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "webm", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    @Test func readsYouTubesHeaderAndIndex() throws {
        let head = try #require(OpusRemux.head(try webm("opus_251_head"), fileLength: 3_433_755))
        #expect(head.timestampScale == 1_000_000)
        #expect(head.segments.count == 22)
        #expect(head.segments.first == .init(offset: 630, size: 164_496, duration: 10.001))
        #expect(head.segments.last.map { $0.offset + $0.size } == 3_433_755)
        #expect(abs(head.segments.reduce(0) { $0 + $1.duration } - 213.061) < 0.0005)
        // dOps: version 0, stereo, 312 samples' pre-skip, 48 kHz, no gain, mapping family 0.
        let dOps: [UInt8] = Array("dOps".utf8) + [0, 2, 0x01, 0x38, 0, 0, 0xBB, 0x80, 0, 0, 0]
        #expect(head.initSegment.starts(with: [0, 0, 0, 28] + Array("ftypiso5".utf8)))
        #expect(head.initSegment.range(of: Data(dOps)) != nil)
    }

    /// The whole file, remuxed a segment at a time, decodes to every packet's samples: 101 packets of 20 ms.
    @Test func remuxedSegmentsDecode() async throws {
        let file = try webm("opus_sine")
        let head = try #require(OpusRemux.head(file, fileLength: Int64(file.count)))
        #expect(head.segments.map { ($0.duration * 1000).rounded() } == [981, 1000, 27])   // ms, to 2.008 s
        var mp4 = head.initSegment
        for (i, segment) in head.segments.enumerated() {
            let bytes = file.subdata(in: Int(segment.offset)..<Int(segment.offset + segment.size))
            mp4 += try #require(OpusRemux.fragment(bytes, sequence: UInt32(i + 1), timestampScale: head.timestampScale))
        }
        let url = URL.temporaryDirectory.appending(path: "opus-\(UUID().uuidString).mp4")
        try mp4.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let asset = AVURLAsset(url: url)
        let track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
        reader.add(output)
        #expect(reader.startReading())
        var frames = 0
        while let buffer = output.copyNextSampleBuffer() { frames += CMSampleBufferGetNumSamples(buffer) }
        #expect(reader.status == .completed)
        #expect(frames == 101 * 960)
    }

    @Test func countsAPacketsSamplesFromItsTOC() {
        #expect(OpusRemux.samples([0xFC, 0xFF]) == 960)            // CELT 20 ms, one frame (YouTube's)
        #expect(OpusRemux.samples([0x7C]) == 960)                  // hybrid 20 ms
        #expect(OpusRemux.samples([0x08 | 1]) == 2 * 960)          // SILK 20 ms, two frames
        #expect(OpusRemux.samples([0x80 | 3, 0x05]) == 5 * 120)    // CELT 2.5 ms, five frames
        #expect(OpusRemux.samples([]) == 0)
    }

    @Test func refusesWhatIsntOpusInWebM() throws {
        #expect(OpusRemux.head(Data(repeating: 0x42, count: 600), fileLength: 600) == nil)
        // The header alone, without its index: nothing to make segments of.
        #expect(OpusRemux.head(try webm("opus_251_head").prefix(259), fileLength: 3_433_755) == nil)
    }

    /// Its URIs are relative, so it plays from wherever OpusServer puts it.
    @Test func playlistNamesItsSegments() {
        let segments = [10.001, 4.5].enumerated().map { YTMClient.Segment(offset: Int64($0), size: 1, duration: $1) }
        let playlist = YTMClient.opusPlaylist(segments)
        #expect(playlist.contains("#EXT-X-TARGETDURATION:11\n"))
        #expect(playlist.contains(#"#EXT-X-MAP:URI="init.mp4""# + "\n#EXTINF:10.001,\n0.m4s\n#EXTINF:4.500,\n1.m4s\n"))
        #expect(playlist.hasSuffix("#EXT-X-ENDLIST\n"))
    }
}
