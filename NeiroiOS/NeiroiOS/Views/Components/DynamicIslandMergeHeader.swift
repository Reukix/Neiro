import Observation
import SwiftUI
import UIKit

/// Isolated scroll-tracking state observed ONLY by `DynamicIslandMergeOverlay` and
/// `ScrollRevealNavTitle`, preventing 120 Hz scroll updates from re-evaluating detail list bodies.
@MainActor @Observable
final class ScrollHeaderState {
    var scrollOffset: CGFloat = 0
    var navTopInset: CGFloat = 56
    var isNavBarRevealed = false

    func update(offset: CGFloat, topInset: CGFloat, artworkSize: CGFloat, topGap: CGFloat, isWide: Bool) {
        scrollOffset = offset
        if topInset > 0 {
            navTopInset = topInset
        }
        let revealed: Bool
        if isWide {
            revealed = offset > 80
        } else {
            let travel = max(max(navTopInset, 44) + topGap + artworkSize / 2 - 29.5, 80)
            revealed = (offset / travel) > 0.85
        }
        if revealed != isNavBarRevealed {
            isNavBarRevealed = revealed
        }
    }
}

/// Isolated navigation bar title that fades in smoothly as the sticky artwork merges into the header.
struct ScrollRevealNavTitle: View {
    let title: String
    let state: ScrollHeaderState
    let artworkSize: CGFloat
    let topGap: CGFloat
    let isWide: Bool

    var body: some View {
        let opacity: Double = {
            if isWide {
                return state.scrollOffset > 130 ? 1 : 0
            }
            let travel = max(max(state.navTopInset, 44) + topGap + artworkSize / 2 - 29.5, 80)
            let progress = min(max(state.scrollOffset / travel, 0), 1)
            return Double(min(max((progress - 0.78) / 0.22, 0), 1))
        }()

        Text(title)
            .font(.headline)
            .lineLimit(1)
            .opacity(opacity)
    }
}

/// Telegram-inspired sticky artwork overlay that tracks scroll position at 120 Hz and organically
/// stretches and merges the album cover or artist portrait into the iPhone's Dynamic Island via a
/// GPU metaball (`alphaThreshold` + `blur`) liquid bridge.
struct DynamicIslandMergeOverlay: View {
    let artworkURL: URL?
    let baseSize: CGFloat
    let baseCornerRadius: CGFloat
    let isCircular: Bool
    let state: ScrollHeaderState
    var topGap: CGFloat = 6

    private var scrollOffset: CGFloat { state.scrollOffset }
    private var navTopInset: CGFloat { state.navTopInset }

    /// Physical Dynamic Island center Y (11pt top + 37pt / 2) in global screen coordinates.
    private let islandTopY: CGFloat = 11
    private let islandWidth: CGFloat = 122
    private let islandHeight: CGFloat = 37
    private let targetSize: CGFloat = 30

    private var islandCenterY: CGFloat { islandTopY + islandHeight / 2 }

    private var hasDynamicIsland: Bool {
        Self.keyWindowTopSafeArea() >= 54
    }

    /// Resting vertical center of the artwork in global screen coordinates (`.ignoresSafeArea(.top)`).
    private var restCenterY: CGFloat {
        max(navTopInset, 44) + topGap + baseSize / 2
    }

    private var travelDistance: CGFloat {
        max(restCenterY - islandCenterY, 80)
    }

    /// Normalized merge progress: `0` at rest, `1` when fully absorbed into the Dynamic Island.
    var progress: CGFloat {
        min(max(scrollOffset / travelDistance, 0), 1)
    }

    var body: some View {
        let p = progress
        let pullDown = max(-scrollOffset, 0)
        let dampedPull = min(pullDown, 120)

        let shrinkCurve = pow(p, 1.3)
        let visualSize: CGFloat = if scrollOffset < 0 {
            baseSize + dampedPull * 0.25
        } else {
            baseSize + (targetSize - baseSize) * shrinkCurve
        }

        let currentCenterY: CGFloat = if scrollOffset < 0 {
            restCenterY + dampedPull * 0.45
        } else {
            max(islandCenterY, restCenterY - scrollOffset)
        }

        // Square album covers smoothly round into a liquid droplet as they approach the island.
        let roundProgress = smoothstep(0.18, 0.72, p)
        let cornerRadius: CGFloat = isCircular
            ? visualSize / 2
            : baseCornerRadius + (visualSize / 2 - baseCornerRadius) * roundProgress

        // Metaball bridge swells right as the artwork touches the Dynamic Island, then vanishes once inside.
        let bridgeFadeIn = smoothstep(0.26, 0.46, p)
        let bridgeFadeOut = 1 - smoothstep(0.95, 1.0, p)
        let bridgeOpacity = hasDynamicIsland ? (bridgeFadeIn * bridgeFadeOut) : 0
        let gooBlur = 15.0 * sin(min(max((p - 0.25) / 0.75, 0), 1) * .pi)

        // Artwork dims & melts seamlessly into the black liquid neck right before entering the island.
        let artworkOpacity = 1 - smoothstep(0.64, 0.92, p)
        let artworkBlur = smoothstep(0.55, 0.90, p) * 6.0
        let shadowOpacity = Double(max(0, 1 - p * 2.2)) * 0.28

        GeometryReader { geo in
            let portraitPhoneWithIsland = hasDynamicIsland && geo.size.width < 560 && geo.size.height > geo.size.width
            let effectiveBridgeOpacity = portraitPhoneWithIsland ? bridgeOpacity : 0

            ZStack(alignment: .top) {
                if effectiveBridgeOpacity > 0.005 {
                    Canvas { ctx, size in
                        ctx.addFilter(.alphaThreshold(min: 0.48, color: .black))
                        ctx.addFilter(.blur(radius: max(1, gooBlur)))
                        ctx.drawLayer { layer in
                            let islandRect = CGRect(
                                x: size.width / 2 - islandWidth / 2,
                                y: islandTopY,
                                width: islandWidth,
                                height: islandHeight
                            )
                            layer.fill(
                                Path(roundedRect: islandRect, cornerRadius: islandHeight / 2),
                                with: .color(.black)
                            )

                            let dropRect = CGRect(
                                x: size.width / 2 - visualSize / 2,
                                y: currentCenterY - visualSize / 2,
                                width: visualSize,
                                height: visualSize
                            )
                            layer.fill(
                                Path(roundedRect: dropRect, cornerRadius: cornerRadius),
                                with: .color(.black)
                            )
                        }
                    }
                    .opacity(effectiveBridgeOpacity)
                }

                if artworkOpacity > 0.005 {
                    ArtworkView(
                        url: artworkURL,
                        cornerRadius: cornerRadius,
                        isCircular: isCircular,
                        pixelSize: 1080
                    )
                    .frame(width: visualSize, height: visualSize)
                    .blur(radius: artworkBlur)
                    .shadow(color: .black.opacity(shadowOpacity), radius: 18, y: 10)
                    .opacity(artworkOpacity)
                    .position(x: geo.size.width / 2, y: currentCenterY)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }

    private func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = min(max((x - edge0) / max(edge1 - edge0, 0.001), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func keyWindowTopSafeArea() -> CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets.top ?? 59
    }
}
