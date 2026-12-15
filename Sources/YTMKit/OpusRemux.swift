import Foundation

/// YouTube's Opus (itag 251) comes in WebM, which AVFoundation won't open; the same packets in fragmented MP4
/// it plays. `head` reads the file's header and index (its first few hundred bytes): the MP4 header to play
/// under and the file's clusters, one HLS segment each. `fragment` turns a segment's bytes into an MP4 fragment.
/// The audio isn't touched: Opus packets go from WebM blocks into an `mdat` as they are.
enum OpusRemux {
    struct Head: Hashable, Sendable {
        /// `ftyp` + `moov`, the header the fragments play under.
        let initSegment: Data
        /// Nanoseconds per tick of the clusters' timestamps.
        let timestampScale: UInt64
        let segments: [YTMClient.Segment]
    }

    /// The header and index at the start of a file `fileLength` long; nil where it isn't Opus in WebM.
    static func head(_ data: Data, fileLength: Int64) -> Head? {
        let b = [UInt8](data)
        // The EBML header, then a Segment that runs past these bytes: its children up to the first cluster.
        guard let ebml = elements(b, 0..<b.count).first, ebml.id == EBMLID.ebml,
              let (id, idLength) = vint(b, ebml.data.upperBound, b.count, marker: true), id == EBMLID.segment,
              let (_, sizeLength) = vint(b, ebml.data.upperBound + idLength, b.count, marker: false)
        else { return nil }
        let segmentStart = ebml.data.upperBound + idLength + sizeLength
        var scale: UInt64 = 1_000_000, ticks: Double?, opusHead: [UInt8]?, cues: [(time: UInt64, offset: Int64)] = []
        for e in elements(b, segmentStart..<b.count) {
            let children = elements(b, e.data)
            switch e.id {
            case EBMLID.info:
                if let s = children.first(where: { $0.id == EBMLID.timestampScale }) { scale = uint(b, s) }
                ticks = children.first { $0.id == EBMLID.duration }.flatMap { float(b, $0) }
            case EBMLID.tracks:
                for entry in children where entry.id == EBMLID.trackEntry {
                    let fields = elements(b, entry.data)
                    guard fields.contains(where: { $0.id == EBMLID.codecID && b[$0.data].elementsEqual("A_OPUS".utf8) })
                    else { continue }
                    opusHead = fields.first { $0.id == EBMLID.codecPrivate }.map { Array(b[$0.data]) }
                }
            case EBMLID.cues:
                for point in children where point.id == EBMLID.cuePoint {
                    let fields = elements(b, point.data)
                    guard let time = fields.first(where: { $0.id == EBMLID.cueTime }),
                          let positions = fields.first(where: { $0.id == EBMLID.cueTrackPositions }),
                          let offset = elements(b, positions.data).first(where: { $0.id == EBMLID.cueClusterPosition })
                    else { continue }
                    cues.append((uint(b, time), Int64(segmentStart) + Int64(uint(b, offset))))
                }
            default: break
            }
        }
        guard let opusHead, let ticks, !cues.isEmpty, let initSegment = MP4.initSegment(opusHead: opusHead)
        else { return nil }
        let seconds = { (ticks: Double) in ticks * Double(scale) / 1e9 }
        cues.sort { $0.offset < $1.offset }
        var segments: [YTMClient.Segment] = []
        for (i, cue) in cues.enumerated() {
            let next = cues.indices.contains(i + 1) ? cues[i + 1] : nil
            let size = (next?.offset ?? fileLength) - cue.offset
            let duration = seconds(next.map { Double($0.time) } ?? ticks) - seconds(Double(cue.time))
            guard size > 0, duration > 0 else { return nil }
            segments.append(.init(offset: cue.offset, size: size, duration: duration))
        }
        return Head(initSegment: initSegment, timestampScale: scale, segments: segments)
    }

    /// A segment's clusters as one MP4 fragment (`moof` + `mdat`), numbered `sequence`; nil where its bytes
    /// aren't whole clusters of unlaced blocks.
    static func fragment(_ data: Data, sequence: UInt32, timestampScale: UInt64) -> Data? {
        let b = [UInt8](data)
        var start: UInt64?, packets: [ArraySlice<UInt8>] = []
        for cluster in elements(b, 0..<b.count) where cluster.id == EBMLID.cluster {
            for e in elements(b, cluster.data) {
                switch e.id {
                case EBMLID.timestamp:
                    if start == nil { start = uint(b, e) }
                case EBMLID.simpleBlock:
                    guard let packet = frame(b, e.data) else { return nil }
                    packets.append(packet)
                case EBMLID.blockGroup:   // the last block, with the padding to drop at the end (kept: ~10 ms)
                    guard let block = elements(b, e.data).first(where: { $0.id == EBMLID.block }),
                          let packet = frame(b, block.data) else { return nil }
                    packets.append(packet)
                default: break
                }
            }
        }
        guard let start, !packets.isEmpty else { return nil }
        // Cluster ticks to 48 kHz samples, Opus's clock whatever the source rate.
        return MP4.fragment(packets, sequence: sequence, decodeTime: start * timestampScale * 48 / 1_000_000)
    }

    /// A block's Opus packet: past its track number, timestamp and flags. Nil where it's laced (several
    /// packets to a block), which YouTube's files don't do.
    private static func frame(_ b: [UInt8], _ block: Range<Int>) -> ArraySlice<UInt8>? {
        guard let (_, trackLength) = vint(b, block.lowerBound, block.upperBound, marker: false) else { return nil }
        let flags = block.lowerBound + trackLength + 2
        guard flags < block.upperBound, b[flags] & 0x06 == 0 else { return nil }
        return b[(flags + 1)..<block.upperBound]
    }

    /// Samples (at 48 kHz) in an Opus packet, from its TOC byte (RFC 6716 §3.1).
    static func samples(_ packet: ArraySlice<UInt8>) -> UInt32 {
        guard let toc = packet.first else { return 0 }
        let config = Int(toc >> 3)
        let frame: UInt32 = switch config {
        case ..<12: [480, 960, 1920, 2880][config & 3]   // SILK: 10, 20, 40, 60 ms
        case ..<16: [480, 960][config & 1]               // hybrid: 10, 20 ms
        default: [120, 240, 480, 960][config & 3]        // CELT: 2.5, 5, 10, 20 ms
        }
        let count: UInt32 = switch toc & 3 {
        case 0: 1
        case 1, 2: 2
        default: packet.count > 1 ? UInt32(packet[packet.startIndex + 1] & 0x3F) : 0
        }
        return frame * count
    }

    // MARK: EBML

    private enum EBMLID {
        static let ebml: UInt64 = 0x1A45_DFA3, segment: UInt64 = 0x1853_8067
        static let info: UInt64 = 0x1549_A966, timestampScale: UInt64 = 0x2A_D7B1, duration: UInt64 = 0x4489
        static let tracks: UInt64 = 0x1654_AE6B, trackEntry: UInt64 = 0xAE, codecID: UInt64 = 0x86
        static let codecPrivate: UInt64 = 0x63A2
        static let cues: UInt64 = 0x1C53_BB6B, cuePoint: UInt64 = 0xBB, cueTime: UInt64 = 0xB3
        static let cueTrackPositions: UInt64 = 0xB7, cueClusterPosition: UInt64 = 0xF1
        static let cluster: UInt64 = 0x1F43_B675, timestamp: UInt64 = 0xE7, simpleBlock: UInt64 = 0xA3
        static let blockGroup: UInt64 = 0xA0, block: UInt64 = 0xA1
    }

    private struct Element {
        let id: UInt64
        let data: Range<Int>
    }

    /// The elements one after another in `range`, up to the first that runs past its end. One of unknown
    /// size runs to the end of `range`.
    private static func elements(_ b: [UInt8], _ range: Range<Int>) -> [Element] {
        var found: [Element] = [], at = range.lowerBound
        while let (id, idLength) = vint(b, at, range.upperBound, marker: true),
              let (size, sizeLength) = vint(b, at + idLength, range.upperBound, marker: false) {
            let start = at + idLength + sizeLength
            let unknown = size == (1 << (7 * UInt64(sizeLength))) - 1
            guard unknown || size <= UInt64(range.upperBound - start) else { break }
            let end = unknown ? range.upperBound : start + Int(size)
            found.append(Element(id: id, data: start..<end))
            at = end
        }
        return found
    }

    /// An EBML variable-length integer at `at`, before `end`: its value (an ID keeps its length marker) and
    /// how many bytes it takes.
    private static func vint(_ b: [UInt8], _ at: Int, _ end: Int, marker: Bool) -> (UInt64, Int)? {
        guard at < end, b[at] != 0 else { return nil }
        let length = b[at].leadingZeroBitCount + 1
        guard at + length <= end else { return nil }
        let first = marker ? b[at] : b[at] & (0xFF >> length)
        return (b[(at + 1)..<(at + length)].reduce(UInt64(first)) { $0 << 8 | UInt64($1) }, length)
    }

    private static func uint(_ b: [UInt8], _ e: Element) -> UInt64 {
        b[e.data].reduce(0) { $0 << 8 | UInt64($1) }
    }

    private static func float(_ b: [UInt8], _ e: Element) -> Double? {
        switch e.data.count {
        case 4: Double(Float(bitPattern: UInt32(uint(b, e))))
        case 8: Double(bitPattern: uint(b, e))
        default: nil
        }
    }
}

// MARK: - MP4

/// The boxes of a fragmented MP4 with one Opus track (ISO/IEC 14496-12, and "Encapsulation of Opus in ISO Base
/// Media File Format" for `Opus` and `dOps`), timed at 48 kHz.
private enum MP4 {
    /// `ftyp` + `moov` for the stream `opusHead` (WebM's CodecPrivate, Ogg's ID header) describes.
    static func initSegment(opusHead h: [UInt8]) -> Data? {
        guard h.count >= 19, h.starts(with: "OpusHead".utf8) else { return nil }
        let channels = h[9], family = h[18]
        guard channels > 0, family == 0 || h.count >= 21 + Int(channels) else { return nil }
        // OpusHead is little-endian; dOps is big-endian, version 0, with the same mapping table.
        let dOps = box("dOps", [0, channels], be16(UInt16(h[11]) << 8 | UInt16(h[10])),
                       be32(UInt32(h[15]) << 24 | UInt32(h[14]) << 16 | UInt32(h[13]) << 8 | UInt32(h[12])),
                       be16(UInt16(h[17]) << 8 | UInt16(h[16])), [family],
                       family == 0 ? [] : Array(h[19..<(21 + Int(channels))]))
        let entry = box("Opus", zeros(6), be16(1), zeros(8), be16(UInt16(channels)), be16(16), zeros(4),
                        be32(48_000 << 16), dOps)
        let stbl = box("stbl", full("stsd", be32(1), entry), full("stts", be32(0)), full("stsc", be32(0)),
                       full("stsz", be32(0), be32(0)), full("stco", be32(0)))
        let minf = box("minf", full("smhd", be32(0)), box("dinf", full("dref", be32(1), full("url ", flags: 1))),
                       stbl)
        let mdia = box("mdia", full("mdhd", zeros(8), be32(48_000), be32(0), be16(0x55C4), be16(0)),
                       full("hdlr", be32(0), Array("soun".utf8), zeros(12), Array("SoundHandler\0".utf8)), minf)
        let tkhd = full("tkhd", flags: 3, zeros(8), be32(1), zeros(4), be32(0), zeros(8), be16(0), be16(0),
                        be16(0x0100), be16(0), matrix, be32(0), be32(0))
        let mvhd = full("mvhd", zeros(8), be32(48_000), be32(0), be32(0x0001_0000), be16(0x0100), zeros(10),
                        matrix, zeros(24), be32(2))
        let mvex = box("mvex", full("trex", be32(1), be32(1), be32(0), be32(0), be32(0)))
        let ftyp = box("ftyp", Array("iso5".utf8), be32(512), Array("iso5iso6mp41".utf8))
        return Data(ftyp + box("moov", mvhd, box("trak", tkhd, mdia), mvex))
    }

    /// `moof` + `mdat`: `packets` one sample each, the first at `decodeTime` (48 kHz samples into the song).
    static func fragment(_ packets: [ArraySlice<UInt8>], sequence: UInt32, decodeTime: UInt64) -> Data? {
        var table: [UInt8] = []
        for packet in packets {
            let duration = OpusRemux.samples(packet)
            guard duration > 0 else { return nil }
            table += be32(duration) + be32(UInt32(packet.count))
        }
        // trun's data offset counts from the moof's first byte to the first packet, past mdat's header.
        let trunSize = 20 + table.count, moofSize = 8 + 16 + 8 + 16 + 20 + trunSize
        let traf = box("traf", full("tfhd", flags: 0x02_0000, be32(1)), full("tfdt", version: 1, be64(decodeTime)),
                       full("trun", flags: 0x301, be32(UInt32(packets.count)), be32(UInt32(moofSize + 8)), table))
        let moof = box("moof", full("mfhd", be32(sequence)), traf)
        var mdat = be32(UInt32(8 + packets.reduce(0) { $0 + $1.count })) + Array("mdat".utf8)
        for packet in packets { mdat += packet }
        return Data(moof + mdat)
    }

    private static let matrix = [0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000].flatMap { be32(UInt32($0)) }

    private static func box(_ type: String, _ parts: [UInt8]...) -> [UInt8] {
        let body = parts.flatMap(\.self)
        return be32(UInt32(8 + body.count)) + Array(type.utf8) + body
    }

    private static func full(_ type: String, version: UInt8 = 0, flags: UInt32 = 0, _ parts: [UInt8]...) -> [UInt8] {
        box(type, [version] + be32(flags).dropFirst(), parts.flatMap(\.self))
    }

    private static func zeros(_ count: Int) -> [UInt8] { [UInt8](repeating: 0, count: count) }
    private static func be16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }
    private static func be32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8(v >> (24 - 8 * $0) & 0xFF) } }
    private static func be64(_ v: UInt64) -> [UInt8] { (0..<8).map { UInt8(v >> (56 - 8 * $0) & 0xFF) } }
}
