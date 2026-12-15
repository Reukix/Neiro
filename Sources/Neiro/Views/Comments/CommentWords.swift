import AppKit
import SwiftUI

/// A comment's words in an `NSTextView`, as SwiftUI's `Text` can't do both: show the pointing hand over a link (a
/// time) and still let the words be selected to copy. A click on a time calls `onTime` with its second; YouTube's
/// emoji come in as attachments. Its height is its lines' at the width it's given, `lineLimit` at most (0: all).
struct CommentWords: NSViewRepresentable {
    let words: NSAttributedString
    let lineLimit: Int
    let onTime: (Double) -> Void

    /// A time's link: this scheme, then its seconds.
    static let scheme = "neiro-time"

    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView(usingTextLayoutManager: false)   // TextKit 1: its layout manager measures the height
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.isVerticallyResizable = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.appearance = NSAppearance(named: .darkAqua)   // Now Playing is always dark
        view.linkTextAttributes = [.foregroundColor: NSColor.linkColor, .cursor: NSCursor.pointingHand]
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        context.coordinator.onTime = onTime
        if !view.attributedString().isEqual(to: words) { view.textStorage?.setAttributedString(words) }
        view.textContainer?.maximumNumberOfLines = lineLimit
        view.textContainer?.lineBreakMode = lineLimit == 0 ? .byWordWrapping : .byTruncatingTail
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: NSTextView, context: Context) -> CGSize? {
        guard let container = view.textContainer, let layout = view.layoutManager else { return nil }
        container.containerSize = CGSize(width: proposal.width ?? .greatestFiniteMagnitude,
                                         height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        return CGSize(width: proposal.width ?? ceil(used.width), height: ceil(used.height))
    }

    func makeCoordinator() -> Coordinator { Coordinator(onTime: onTime) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onTime: (Double) -> Void

        init(onTime: @escaping (Double) -> Void) { self.onTime = onTime }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let url = link as? URL, url.scheme == CommentWords.scheme,
                  let seconds = Double(url.absoluteString.dropFirst(CommentWords.scheme.count + 1))
            else { return false }
            onTime(seconds)
            return true
        }
    }
}
