import Foundation

/// LRCLib (lrclib.net), the open lyrics database: synced lyrics for songs YouTube Music has none
/// timed for, and words for songs it has none at all. No key, no account.
extension YTMClient {
    /// LRCLib asks clients to name themselves; nothing about the listener goes with it.
    static let lrclibAgent = "Neiro (dev.neiro.macos)"

    /// `GET /api/get`: the best match for the song, by its title, artist, album and length (LRCLib
    /// matches the length to ±2 s). Nil when it has no such song, or it's instrumental.
    func lrclibLyrics(title: String, artist: String, album: String?, duration: TimeInterval?) async throws -> Lyrics? {
        var url = URLComponents(string: "https://lrclib.net/api/get")!
        var query = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if let album { query.append(URLQueryItem(name: "album_name", value: album)) }
        if let duration { query.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        url.queryItems = query
        // A literal `+` would arrive as a space.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: url.url!, timeoutInterval: 15)
        request.httpShouldHandleCookies = false
        request.setValue(Self.lrclibAgent, forHTTPHeaderField: "User-Agent")
        do {
            return Pages.lrclib(try await send(request))
        } catch YTMError.http(404, _) {
            return nil
        }
    }
}

extension Pages {
    /// An LRCLib record: `syncedLyrics` (LRC) when it has them, else `plainLyrics`; both null when
    /// it's `instrumental`.
    static func lrclib(_ v: JSON) -> Lyrics? {
        let synced = lrc(v["syncedLyrics"].string ?? "")
        if !synced.isEmpty { return Lyrics(lines: synced, source: "LRCLib") }
        guard let plain = v["plainLyrics"].string, !plain.isEmpty else { return nil }
        let lines = plain.trimmingCharacters(in: .newlines).components(separatedBy: "\n")
        return Lyrics(lines: lines.map { Lyrics.Line(text: $0, start: nil) }, source: "LRCLib")
    }

    /// LRC: `[mm:ss.xx]` (or `.xxx`, or `:xx`/`:xxx` as NetEase/QQ sometimes emit) before each line's
    /// words, several when a line repeats. Tags that aren't times (`[ar:…]`, `[offset:…]`) and untimed
    /// lines are skipped.
    static func lrc(_ text: String) -> [Lyrics.Line] {
        var lines: [Lyrics.Line] = []
        for row in text.split(whereSeparator: \.isNewline) {
            var rest = row.drop { $0 == "\u{FEFF}" || $0.isWhitespace }
            var starts: [TimeInterval] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]"),
                  let start = lrcTime(rest[rest.index(after: rest.startIndex)..<close]) {
                starts.append(start)
                rest = rest[rest.index(after: close)...]
                let afterSpaces = rest.drop(while: \.isWhitespace)
                if afterSpaces.first == "[" { rest = afterSpaces }
            }
            let cleaned = String(rest).replacing(/<\d{1,3}:\d{2}(?:[.:,]\d{1,3})?>/, with: "")
            let words = cleaned.trimmingCharacters(in: .whitespaces)
            lines += starts.map { Lyrics.Line(text: words, start: $0) }
        }
        return lines.sorted { ($0.start ?? 0) < ($1.start ?? 0) }
    }

    /// `mm:ss.xx`, `mm:ss.xxx`, `mm:ss:xx`, `mm:ss:xxx`, `mm:ss,xx`, or `mm:ss` in seconds.
    private static func lrcTime(_ tag: Substring) -> TimeInterval? {
        let trimmed = tag.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(separator: ":")
        if parts.count == 2 {
            guard let minutes = Double(parts[0]), minutes >= 0,
                  let seconds = Double(parts[1].replacing(",", with: ".")), seconds >= 0 else { return nil }
            return minutes * 60 + seconds
        }
        if parts.count == 3 {
            guard let minutes = Double(parts[0]), minutes >= 0,
                  let seconds = Double(parts[1]), seconds >= 0,
                  !parts[2].isEmpty, parts[2].allSatisfy(\.isASCII), parts[2].allSatisfy(\.isNumber),
                  let fraction = Double("0.\(parts[2])") else { return nil }
            return minutes * 60 + seconds + fraction
        }
        return nil
    }
}
