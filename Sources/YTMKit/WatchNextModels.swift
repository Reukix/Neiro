import Foundation

/// A song's watch-next tabs: its Lyrics and Related pages, and its comments' first page.
public struct WatchNext: Sendable, Hashable {
    public let lyricsID: String?
    public let relatedID: String?
    public let commentsToken: String?
}

/// A song's lyrics: YouTube Music's, NetEase's, QQ Music's or LRCLib's, timed when available.
public struct Lyrics: Sendable, Hashable, Codable {
    public struct Line: Sendable, Hashable, Codable {
        public let text: String
        /// Seconds into the song it's sung at; nil in plain lyrics.
        public let start: TimeInterval?
        /// Optional translated line (e.g. Chinese translation from NetEase or QQ Music).
        public let translation: String?

        public init(text: String, start: TimeInterval?, translation: String? = nil) {
            self.text = text
            self.start = start
            self.translation = translation
        }
    }

    /// The lines, an empty one between verses (or, timed, for a pause).
    public let lines: [Line]
    /// Where they're from ("Source: Musixmatch", "LRCLib").
    public let source: String?

    public init(lines: [Line], source: String?) {
        self.lines = lines
        self.source = source
    }

    /// Timed lyrics, which follow the song.
    public var isSynced: Bool { lines.first?.start != nil }

    /// Whether at least one line carries a translated line.
    public var hasTranslation: Bool {
        lines.contains { $0.translation?.isEmpty == false }
    }

    /// True when the lyrics are already primarily Chinese (Han characters without Japanese kana or
    /// Korean Hangul), so automatic mode does not need to look up a Chinese translation.
    public var isPredominantlyChinese: Bool {
        var han = 0
        var kanaOrHangul = 0
        var otherLetters = 0
        for line in lines {
            for scalar in line.text.unicodeScalars {
                switch scalar.value {
                case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x20000...0x2A6DF:
                    han += 1
                case 0x3040...0x30FF, 0x31F0...0x31FF, 0xAC00...0xD7AF, 0x1100...0x11FF:
                    kanaOrHangul += 1
                default:
                    if CharacterSet.letters.contains(scalar) { otherLetters += 1 }
                }
            }
        }
        let total = han + kanaOrHangul + otherLetters
        guard han > 0, kanaOrHangul == 0, total > 0 else { return false }
        return Double(han) / Double(total) >= 0.35
    }

    /// The line being sung at `time`: the last one started. Nil before the first, and in plain lyrics.
    public func line(at time: TimeInterval) -> Int? {
        guard isSynced else { return nil }
        var low = 0
        var high = lines.count
        while low < high {
            let mid = low + (high - low) / 2
            if (lines[mid].start ?? .infinity) <= time {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low == 0 ? nil : low - 1
    }
}

/// Now Playing's Related tab: songs, playlists and artists like the song, then a word about its artist.
public struct RelatedPage: Sendable, Hashable {
    public let shelves: [Shelf]
    /// "About the artist", when YouTube Music has it.
    public let about: String?

    public init(shelves: [Shelf], about: String?) {
        self.shelves = shelves
        self.about = about
    }
}
