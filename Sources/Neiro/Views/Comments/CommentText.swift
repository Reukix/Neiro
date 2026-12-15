import AppKit
import SwiftUI
import YTMKit

/// A comment's words: four lines, then Read More for the rest. Selectable, to copy. As on YouTube, a time in them
/// ("2:42:13") is a link that plays the song from there, and YouTube's own emoji (":elbowcough:") are pictures, at
/// the text's size, once they've loaded.
struct CommentText: View {
    let text: String
    /// The times in `text` that seek.
    var times: [Comment.Time] = []
    /// YouTube's emoji pictures, by shortcut.
    var emojis: [String: URL] = [:]
    @Environment(Player.self) private var player
    @State private var isExpanded = false
    @State private var pictures: [URL: CGImage] = [:]

    var body: some View {
        // ponytail: "long" by its length, not by measuring four lines; measure if short ones get a needless Read More.
        let isLong = text.count > 180 || text.count(where: \.isNewline) > 3
        let shortcuts = shortcuts
        VStack(alignment: .leading, spacing: 2) {
            CommentWords(words: words(shortcuts), lineLimit: isExpanded ? 0 : 4) { player.play(at: $0) }
            if isLong {
                Button(isExpanded ? "Show Less" : "Read More") { isExpanded.toggle() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: Set(shortcuts.map(\.picture))) { await loadPictures(shortcuts) }
    }

    /// The emoji written in it that YouTube has pictures for.
    private var shortcuts: [(range: Range<String.Index>, picture: URL)] {
        guard !emojis.isEmpty, text.contains(":") else { return [] }
        return text.matches(of: /:[A-Za-z0-9_\-]+:/).compactMap { match in
            emojis[String(match.output)].map { (match.range, $0) }
        }
    }

    /// The words, 13 pt white on Now Playing's dark, each time for the song playing a link to its second, and each
    /// emoji whose picture is in drawn as it: 16 pt, sitting on the line as a letter would.
    private func words(_ shortcuts: [(range: Range<String.Index>, picture: URL)]) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 2
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white, .paragraphStyle: style
        ]
        let words = NSMutableAttributedString(string: text, attributes: attributes)
        for time in times where time.videoID == player.current?.videoID {
            guard let url = URL(string: "\(CommentWords.scheme):\(time.seconds)") else { continue }
            words.addAttribute(.link, value: url, range: NSRange(time.range, in: text))
        }
        for shortcut in shortcuts.reversed() {   // from the end, so the ranges before it stay put
            guard let picture = pictures[shortcut.picture] else { continue }
            let attachment = NSTextAttachment()
            attachment.image = NSImage(cgImage: picture, size: CGSize(width: 16, height: 16))
            attachment.bounds = CGRect(x: 0, y: -3, width: 16, height: 16)
            let emoji = NSMutableAttributedString(attachment: attachment)
            emoji.addAttributes(attributes, range: NSRange(location: 0, length: emoji.length))
            words.replaceCharacters(in: NSRange(shortcut.range, in: text), with: emoji)
        }
        return words
    }

    private func loadPictures(_ shortcuts: [(range: Range<String.Index>, picture: URL)]) async {
        for url in Set(shortcuts.map(\.picture)) where pictures[url] == nil {
            if let picture = await Covers.image(for: url) { pictures[url] = picture }
        }
    }
}
