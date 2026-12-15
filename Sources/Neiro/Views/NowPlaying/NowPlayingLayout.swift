import CoreGraphics

/// Sizes and spacing for Now Playing's body below its header, scaling down smoothly so the cover,
/// controls, volume slider and side panel all fit down to the window's 980×600 minimum size —
/// for both square album art and 16:9 videos — while keeping the full design dimensions when
/// there is room.
struct NowPlayingLayout: Equatable, Sendable {
    let coverSize: CGSize
    let controlsWidth: CGFloat
    let panelWidth: CGFloat
    /// The widest the panel can be dragged here: the player column keeps room for its controls.
    let maxPanelWidth: CGFloat
    let columnSpacing: CGFloat
    let leadingPadding: CGFloat
    let trailingPadding: CGFloat
    let topPadding: CGFloat
    let bottomPadding: CGFloat
    let stackSpacing: CGFloat
    let titleTopPadding: CGFloat
    let transportSpacing: CGFloat
    let volumeWidth: CGFloat

    /// Non-cover fixed heights inside `PlayerColumn`: title + artist (~47), seek bar + times (31),
    /// transport play button (62), volume slider + thumb clearance (24), plus small safety margin.
    static let fixedChromeHeight: CGFloat = 166

    /// Total estimated height of `PlayerColumn` for this layout.
    var estimatedColumnHeight: CGFloat {
        coverSize.height + Self.fixedChromeHeight + titleTopPadding + stackSpacing * 4
    }

    /// Computes layout metrics for the region below Now Playing's header (`availableSize`), with the panel as wide as
    /// it was dragged (`PanelResizeEdge`), between its design width and `maxPanelWidth`.
    static func fit(in availableSize: CGSize, isVideo: Bool, panelWidth requested: CGFloat = WindowChrome.panelWidth)
        -> Self {
        let width = max(availableSize.width, 0)
        let height = max(availableSize.height, 0)

        // 0 at the minimum window's body height, 1 at spacious sizes.
        let minimumBodyHeight = 600 - WindowChrome.topInset - WindowChrome.toolbarHeight
        let hScale = clamp((height - minimumBodyHeight) / (680 - minimumBodyHeight), min: 0, max: 1)
        let wScale = clamp((width - 980) / (1140 - 980), min: 0, max: 1)

        let topPadding = WindowChrome.panelGap
        let bottomPadding = WindowChrome.sideInset
        let leadingPadding = lerp(36, 56, wScale).rounded()
        let trailingPadding = WindowChrome.sideInset
        let columnSpacing = lerp(32, 48, wScale).rounded()
        let maxPanelWidth = max(WindowChrome.panelWidth,
                                min(640, width - leadingPadding - trailingPadding - columnSpacing - 340))
        let panelWidth = clamp(requested, min: WindowChrome.panelWidth, max: maxPanelWidth)

        let stackSpacing = lerp(12, 16, hScale).rounded()
        let titleTopPadding = lerp(2, 6, hScale).rounded()

        let availableColumnWidth = max(240, width - leadingPadding - trailingPadding - columnSpacing - panelWidth)
        let availableBodyHeight = max(0, height - topPadding - bottomPadding)
        let chromeHeight = fixedChromeHeight + titleTopPadding + stackSpacing * 4
        let maxCoverHeight = max(140, availableBodyHeight - chromeHeight)

        let coverSize: CGSize
        if isVideo {
            let maxWidth = min(600, availableColumnWidth)
            let widthFromHeight = maxCoverHeight * 16 / 9
            let fittedWidth = min(maxWidth, widthFromHeight).rounded(.down)
            let fittedHeight = min(338, (fittedWidth * 9 / 16).rounded())
            coverSize = CGSize(width: max(200, fittedWidth), height: max(112, fittedHeight))
        } else {
            let side = min(380, availableColumnWidth, maxCoverHeight).rounded(.down)
            let clamped = max(140, side)
            coverSize = CGSize(width: clamped, height: clamped)
        }

        // Transport buttons total 234 pt (38+48+62+48+38); 4 gaps of 18 = 306 pt, 4 gaps of 22 = 322 pt.
        let controlsWidth = min(availableColumnWidth, max(coverSize.width, 306)).rounded(.down)
        let transportSpacing: CGFloat = controlsWidth < 322 ? 18 : 22
        let volumeWidth = min(controlsWidth, isVideo ? 300 : 240)

        return Self(
            coverSize: coverSize,
            controlsWidth: controlsWidth,
            panelWidth: panelWidth,
            maxPanelWidth: maxPanelWidth,
            columnSpacing: columnSpacing,
            leadingPadding: leadingPadding,
            trailingPadding: trailingPadding,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
            stackSpacing: stackSpacing,
            titleTopPadding: titleTopPadding,
            transportSpacing: transportSpacing,
            volumeWidth: volumeWidth
        )
    }

    private static func clamp(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        Swift.min(upper, Swift.max(lower, value))
    }

    private static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }
}
