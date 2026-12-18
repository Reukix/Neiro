import Foundation

/// YouTube's audio files are fragmented MP4, and given one whole, AVFoundation reads all of it before
/// it plays a note: seconds for a song, minutes for a two-hour mix. Each format says where its `sidx`
/// index sits; read just that, and an HLS playlist of byte ranges into the same file lets
/// AVFoundation stream it a segment at a time.
extension YTMClient {
    struct Segment: Hashable, Sendable {
        let offset: Int64
        let size: Int64
        let duration: Double
    }

    /// `stream` with `playlist` filled in, or unchanged where the index can't be read.
    func withPlaylist(_ stream: ResolvedStream) async -> ResolvedStream {
        guard !stream.isHLS, stream.playlist == nil,
              let initRange = stream.initRange, let indexRange = stream.indexRange,
              let data = try? await bytes(of: stream.url, indexRange, timeout: 10),
              let segments = Self.segments(sidx: data, endingAt: indexRange.upperBound) else { return stream }
        var stream = stream
        stream.segments = segments
        stream.playlist = Self.playlist(url: stream.url, initRange: initRange, segments: segments)
        return stream
    }

    /// The first or last `seconds` of a file stream, for decoding: its header and the segments that
    /// cover them, a small MP4 of their own. Nil where the stream has no index or the bytes won't come.
    public func clip(of stream: ResolvedStream, seconds: Double, atEnd: Bool) async -> AudioClip? {
        guard let all = stream.segments, let (picked, startsAt) = Self.pick(all, seconds: seconds, atEnd: atEnd)
        else { return nil }
        if let opus = stream.opus {
            var data = opus.initSegment
            for segment in picked {
                guard let i = all.firstIndex(of: segment), let fragment = try? await opusFragment(of: stream, at: i)
                else { return nil }
                data += fragment
            }
            return AudioClip(data: data, startsAt: startsAt)
        }
        guard let initRange = stream.initRange, let first = picked.first, let last = picked.last,
              let header = try? await bytes(of: stream.url, initRange, timeout: 15),
              let body = try? await bytes(of: stream.url, first.offset...(last.offset + last.size - 1), timeout: 15)
        else { return nil }
        return AudioClip(data: header + body, startsAt: startsAt)
    }

    /// The fewest segments from one end that cover `seconds`, and where the first of them starts.
    static func pick(_ segments: [Segment], seconds: Double, atEnd: Bool) -> ([Segment], startsAt: Double)? {
        var picked: [Segment] = [], covered = 0.0
        for segment in atEnd ? segments.reversed() : segments {
            guard covered < seconds else { break }
            picked.append(segment)
            covered += segment.duration
        }
        guard !picked.isEmpty else { return nil }
        let total = segments.reduce(0) { $0 + $1.duration }
        return atEnd ? (picked.reversed(), total - covered) : (picked, 0)
    }

    /// An Opus stream's segment `index` as an MP4 fragment: its WebM clusters fetched and remuxed. Throws
    /// googlevideo's refusal (`YTMError.http`), or why no answer came (offline, timed out).
    public func opusFragment(of stream: ResolvedStream, at index: Int) async throws -> Data {
        guard let opus = stream.opus, opus.segments.indices.contains(index) else { throw YTMError.noAudioStream }
        let segment = opus.segments[index]
        let data = try await bytes(of: stream.url, segment.offset...(segment.offset + segment.size - 1), timeout: 15)
        guard let fragment = OpusRemux.fragment(data, sequence: UInt32(index + 1), timestampScale: opus.timestampScale)
        else { throw YTMError.badResponse("segment \(index) isn't whole clusters") }
        return fragment
    }

    /// A byte range of a googlevideo file. Any answer but 206 throws as `YTMError.http`.
    func bytes(of url: URL, _ range: ClosedRange<Int64>, timeout: TimeInterval) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpShouldHandleCookies = false
        request.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
        let (data, response) = try await session.dataWithTLSRetry(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 206 else { throw YTMError.http(status: status, message: "") }
        return data
    }

    /// The subsegments a `sidx` box lists, at their byte offsets in the file. `end` is the offset of
    /// the box's last byte: offsets count from just past it.
    static func segments(sidx: Data, endingAt end: Int64) -> [Segment]? {
        let bytes = [UInt8](sidx)
        func uint(_ at: Int, _ count: Int) -> UInt64? {
            guard at + count <= bytes.count else { return nil }
            return bytes[at..<at + count].reduce(0) { $0 << 8 | UInt64($1) }
        }
        guard bytes.count >= 32, bytes[4..<8].elementsEqual("sidx".utf8),
              let timescale = uint(16, 4), timescale > 0 else { return nil }
        let v1 = bytes[8] == 1   // version 1 has 64-bit earliest_presentation_time and first_offset
        guard let firstOffset = v1 ? uint(28, 8) : uint(24, 4), let count = uint(v1 ? 38 : 30, 2) else { return nil }
        var at = v1 ? 40 : 32
        var offset = end + 1 + Int64(firstOffset)
        var segments: [Segment] = []
        for _ in 0..<count {
            // reference_type 1 points at another sidx; YouTube's files don't nest them.
            guard let reference = uint(at, 4), let duration = uint(at + 4, 4), reference >> 31 == 0 else { return nil }
            let size = Int64(reference & 0x7fff_ffff)
            guard size > 0 else { return nil }
            segments.append(Segment(offset: offset, size: size, duration: Double(duration) / Double(timescale)))
            offset += size
            at += 12
        }
        return segments.isEmpty ? nil : segments
    }

    static func playlist(url: URL, initRange: ClosedRange<Int64>, segments: [Segment]) -> String {
        let target = Int((segments.map(\.duration).max() ?? 1).rounded(.up))
        var lines = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-TARGETDURATION:\(target)",
                     "#EXT-X-PLAYLIST-TYPE:VOD",
                     "#EXT-X-MAP:URI=\"\(url.absoluteString)\","
                        + "BYTERANGE=\"\(initRange.count)@\(initRange.lowerBound)\""]
        for segment in segments {
            lines += [String(format: "#EXTINF:%.3f,", segment.duration),
                      "#EXT-X-BYTERANGE:\(segment.size)@\(segment.offset)", url.absoluteString]
        }
        lines.append("#EXT-X-ENDLIST")
        return lines.joined(separator: "\n") + "\n"
    }

    /// An Opus stream's playlist, its URIs relative to wherever it's served: `init.mp4`, then `<i>.m4s`.
    static func opusPlaylist(_ segments: [Segment]) -> String {
        let target = Int((segments.map(\.duration).max() ?? 1).rounded(.up))
        var lines = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-TARGETDURATION:\(target)", "#EXT-X-PLAYLIST-TYPE:VOD",
                     #"#EXT-X-MAP:URI="init.mp4""#]
        for (i, segment) in segments.enumerated() {
            lines += [String(format: "#EXTINF:%.3f,", segment.duration), "\(i).m4s"]
        }
        lines.append("#EXT-X-ENDLIST")
        return lines.joined(separator: "\n") + "\n"
    }
}
