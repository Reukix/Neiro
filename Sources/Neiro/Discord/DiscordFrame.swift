import Foundation

/// One message on Discord's IPC socket: the opcode and the JSON's length, each a little-endian
/// UInt32, then the JSON.
struct DiscordFrame: Equatable, Sendable {
    enum Opcode: UInt32, Sendable { case handshake, frame, close, ping, pong }

    /// Bytes that can't be a frame: the stream is out of step, so the connection is done.
    struct Corrupt: Error {}

    var opcode: Opcode
    var payload: Data

    var encoded: Data {
        var data = Data()
        for word in [opcode.rawValue, UInt32(payload.count)] {
            withUnsafeBytes(of: word.littleEndian) { data.append(contentsOf: $0) }
        }
        return data + payload
    }

    /// A field at the top of the JSON (`cmd`, `evt`, `data`…).
    subscript(key: String) -> Any? {
        ((try? JSONSerialization.jsonObject(with: payload)) as? [String: Any])?[key]
    }

    /// Takes the first whole frame off the front of `buffer`; nil while it's still arriving. A read
    /// from the socket can end anywhere, even inside the header.
    static func next(from buffer: inout Data) throws -> DiscordFrame? {
        guard buffer.count >= 8 else { return nil }
        let (code, length) = buffer.withUnsafeBytes {
            (UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)),
             Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self))))
        }
        // Discord's replies are a few KB; anything near a megabyte is garbage, not a slow frame.
        guard let opcode = Opcode(rawValue: code), length < 1 << 20 else { throw Corrupt() }
        let start = buffer.startIndex
        guard buffer.count >= 8 + length else { return nil }
        let frame = DiscordFrame(opcode: opcode, payload: Data(buffer[start + 8 ..< start + 8 + length]))
        buffer.removeSubrange(start ..< start + 8 + length)
        return frame
    }
}
