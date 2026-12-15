import Foundation
import SwiftUI
import YTMKit

/// What shows beside the listening cat icon in the macOS menu bar.
enum MenuBarDisplayMode: String, CaseIterable, Identifiable {
    case iconOnly
    case title
    case lyrics

    static let key = "menuBarDisplay"
    static let prefersTranslationKey = "menuBarLyricsTranslation"
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .iconOnly: "Icon only"
        case .title: "Song title"
        case .lyrics: "Live lyrics"
        }
    }

    /// Reads the stored mode, migrating the legacy boolean `menuBarTitle` if no mode has been chosen yet.
    static func current(in defaults: UserDefaults = .standard) -> Self {
        if let raw = defaults.string(forKey: key), let mode = Self(rawValue: raw) { return mode }
        if defaults.object(forKey: "menuBarTitle") != nil {
            return defaults.bool(forKey: "menuBarTitle") ? .title : .iconOnly
        }
        return .lyrics
    }

    static func prefersTranslation(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: prefersTranslationKey)
    }
}

/// Computes the compact menu bar status text (live synced lyric line or song title), truncated by
/// visual display width so CJK characters don't crowd the menu bar.
enum MenuBarDisplay {
    static let maxColumns = 34

    static func text(
        mode: MenuBarDisplayMode,
        song: QueueItem?,
        isPlaying: Bool,
        lyrics: Lyrics?,
        position: Double,
        preferTranslation: Bool = false
    ) -> String? {
        guard let song else { return nil }
        switch mode {
        case .iconOnly:
            return nil
        case .title:
            return truncate(song.title)
        case .lyrics:
            if isPlaying, let lyrics, lyrics.isSynced,
               let index = lyrics.line(at: position),
               lyrics.lines.indices.contains(index) {
                let entry = lyrics.lines[index]
                if preferTranslation,
                   let translated = entry.translation?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !translated.isEmpty {
                    return truncate(translated)
                }
                let line = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !line.isEmpty { return truncate(line) }
            }
            return truncate(song.title)
        }
    }

    /// Truncates `text` to at most `maxColumns` visual columns (wide CJK/fullwidth glyphs count as 2).
    static func truncate(_ text: String, maxColumns: Int = maxColumns) -> String {
        var columns = 0
        var result = ""
        for character in text {
            let width = isWide(character) ? 2 : 1
            if columns + width > maxColumns {
                // Leave room for the ellipsis without exceeding the budget.
                while !result.isEmpty, columns + 1 > maxColumns {
                    let removed = result.removeLast()
                    columns -= isWide(removed) ? 2 : 1
                }
                return result.trimmingCharacters(in: .whitespaces) + "…"
            }
            result.append(character)
            columns += width
        }
        return result
    }

    private static func isWide(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3,
             0xF900...0xFAFF, 0xFE10...0xFE6F, 0xFF00...0xFF60,
             0xFFE0...0xFFE6, 0x20000...0x2FFFD, 0x30000...0x3FFFD:
            return true
        default:
            return false
        }
    }
}
