import SwiftUI

/// Now Playing panel's leading edge: drag it to make the panel wider or narrower (the width is remembered), or
/// double-click it for the design width again. The pointer becomes the column-resize one over it.
struct PanelResizeEdge: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    /// The width when the drag began.
    @State private var start: Double?

    var body: some View {
        Color.clear
            .frame(width: 8)
            .contentShape(.rect)
            .pointerStyle(.columnResize(directions: .all))
            .gesture(drag)
            .onTapGesture(count: 2) { width = range.lowerBound }   // a split view's divider does the same
            .offset(x: -4)   // straddles the edge
            .accessibilityHidden(true)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { drag in
                let from = start ?? width
                start = from
                width = min(max(from - drag.translation.width, range.lowerBound), range.upperBound)
            }
            .onEnded { _ in start = nil }
    }
}
