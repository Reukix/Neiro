import SwiftUI

/// Comments on their way: grey stand-ins shaped like them, a light passing over them.
struct CommentSkeleton: View {
    var count = 5
    var isReply = false
    /// Bars of a few lengths, as comments are.
    private static let widths: [[CGFloat]] = [[96, 260, 160], [118, 240, 112], [80, 264, 200], [106, 218, 140],
                                              [90, 246, 180]]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<count, id: \.self) { row in
                let widths = Self.widths[row % Self.widths.count]
                HStack(alignment: .top, spacing: isReply ? 8 : 10) {
                    Circle().frame(width: isReply ? 24 : 32, height: isReply ? 24 : 32)
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(isReply ? widths.dropLast() : widths[...], id: \.self) { width in
                            Capsule().frame(width: isReply ? width * 0.8 : width, height: 9)
                        }
                        Capsule().frame(width: 84, height: 9).padding(.top, 5)
                    }
                    .padding(.top, 3)
                }
                .padding(.vertical, isReply ? 8 : 12)
                .padding(.horizontal, isReply ? 0 : 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .shimmering()
        .foregroundStyle(.fill.tertiary)
        .accessibilityElement()
        .accessibilityLabel(isReply ? "Loading replies" : "Loading comments")
    }
}
