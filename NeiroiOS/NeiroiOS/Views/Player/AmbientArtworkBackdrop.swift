import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Nine-vertex spatial color palette extracted directly from an album cover's 3×3 regions so the
/// Now Playing background mirrors the cover's exact color fields (Apple Music fluid mesh style).
struct AmbientPalette: Equatable, Sendable {
    struct RGB: Equatable, Sendable {
        let r: Double
        let g: Double
        let b: Double

        var color: Color { Color(red: r, green: g, blue: b) }
    }

    /// 9 colors ordered row-major for a 3×3 `MeshGradient`.
    let vertices: [RGB]

    var colors: [Color] { vertices.map(\.color) }

    static let fallback = AmbientPalette(vertices: [
        RGB(r: 0.24, g: 0.20, b: 0.34), RGB(r: 0.16, g: 0.15, b: 0.26), RGB(r: 0.28, g: 0.22, b: 0.36),
        RGB(r: 0.19, g: 0.16, b: 0.29), RGB(r: 0.11, g: 0.11, b: 0.18), RGB(r: 0.22, g: 0.18, b: 0.30),
        RGB(r: 0.14, g: 0.13, b: 0.22), RGB(r: 0.10, g: 0.10, b: 0.16), RGB(r: 0.18, g: 0.16, b: 0.26),
    ])
}

/// Thread-safe cache and off-main-thread 3×3 spatial palette + pre-blurred aura generator
/// so Now Playing renders at locked 120 Hz ProMotion with zero live Gaussian blur cost.
actor AmbientPaletteCache {
    static let shared = AmbientPaletteCache()

    private struct Entry {
        let palette: AmbientPalette
        let blurredAura: UIImage?
    }

    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var cache: [URL: Entry] = [:]

    func palette(for url: URL?) async -> (AmbientPalette, UIImage?) {
        guard let url else { return (.fallback, nil) }
        if let hit = cache[url] {
            return (hit.palette, hit.blurredAura)
        }
        let image = await ArtworkImageCache.shared.image(for: url, pixels: 180)
        guard let image, let cgImage = image.cgImage else {
            return (.fallback, nil)
        }
        let extracted = Self.extractPalette(from: cgImage)
        let aura = await Self.makeBlurredAura(from: cgImage)?.byPreparingForDisplay()
        if cache.count > 80 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[url] = Entry(palette: extracted, blurredAura: aura)
        return (extracted, aura)
    }

    /// Pre-blurs a tiny 96×96 artwork copy once off the main thread so the live Metal view never
    /// pays a per-frame full-screen Gaussian blur pass.
    private static func makeBlurredAura(from cgImage: CGImage) -> UIImage? {
        let side = 96
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let smallCG = ctx.makeImage() else { return nil }

        let input = CIImage(cgImage: smallCG)
        let extent = input.extent
        let saturate = CIFilter.colorControls()
        saturate.inputImage = input
        saturate.saturation = 1.38
        saturate.brightness = -0.02

        let clamped = (saturate.outputImage ?? input).clampedToExtent()
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = clamped
        blur.radius = 12
        guard let blurred = blur.outputImage?.cropped(to: extent),
              let outCG = ciContext.createCGImage(blurred, from: extent) else {
            return nil
        }
        return UIImage(cgImage: outCG)
    }

    /// Downsamples the artwork into a 24×24 RGBA grid, computes saturation-weighted averages across
    /// 3×3 spatial cells, and balances saturation & luminance so white lyrics and controls always stay crisp.
    private static func extractPalette(from cgImage: CGImage) -> AmbientPalette {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return .fallback
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        // Sample 3×3 spatial regions (8×8 pixels each), preserving top/bottom & left/right color placement.
        var cellColors: [AmbientPalette.RGB] = []
        cellColors.reserveCapacity(9)

        var mostVibrant = (score: -1.0, r: 0.35, g: 0.28, b: 0.45)
        var secondVibrant = (score: -1.0, r: 0.20, g: 0.24, b: 0.36)
        var deepestTone = (score: Double.greatestFiniteMagnitude, r: 0.12, g: 0.12, b: 0.16)

        for row in 0..<3 {
            for col in 0..<3 {
                var sumR = 0.0, sumG = 0.0, sumB = 0.0, sumW = 0.0
                for dy in 0..<8 {
                    let y = row * 8 + dy
                    for dx in 0..<8 {
                        let x = col * 8 + dx
                        let offset = (y * side + x) * 4
                        let r = Double(pixels[offset]) / 255.0
                        let g = Double(pixels[offset + 1]) / 255.0
                        let b = Double(pixels[offset + 2]) / 255.0

                        let (h, s, v) = rgbToHSV(r: r, g: g, b: b)
                        // Weight saturated mid-tones higher so dark borders or white text don't wash out pigment.
                        let lumWeight = (v > 0.08 && v < 0.94) ? 1.0 : 0.32
                        let w = (0.22 + s * 1.45) * lumWeight
                        sumR += r * w
                        sumG += g * w
                        sumB += b * w
                        sumW += w

                        let vibScore = s * (1.0 - abs(v - 0.56))
                        if vibScore > mostVibrant.score {
                            mostVibrant = (vibScore, r, g, b)
                        } else if vibScore > secondVibrant.score {
                            let (mh, _, _) = rgbToHSV(r: mostVibrant.r, g: mostVibrant.g, b: mostVibrant.b)
                            let hueDiff = min(abs(h - mh), 1.0 - abs(h - mh))
                            if hueDiff > 0.08 {
                                secondVibrant = (vibScore, r, g, b)
                            }
                        }
                        if v > 0.08 && v < deepestTone.score {
                            deepestTone = (v, r, g, b)
                        }
                    }
                }

                let avgR = sumW > 0 ? sumR / sumW : 0.18
                let avgG = sumW > 0 ? sumG / sumW : 0.16
                let avgB = sumW > 0 ? sumB / sumW : 0.24
                cellColors.append(AmbientPalette.RGB(r: avgR, g: avgG, b: avgB))
            }
        }

        // Inject vibrant & deep anchor tones gently into opposing pockets so low-contrast covers stay dimensional.
        let vibrantA = AmbientPalette.RGB(r: mostVibrant.r, g: mostVibrant.g, b: mostVibrant.b)
        let vibrantB = secondVibrant.score > 0.05
            ? AmbientPalette.RGB(r: secondVibrant.r, g: secondVibrant.g, b: secondVibrant.b)
            : vibrantA
        let deepAnchor = AmbientPalette.RGB(r: deepestTone.r, g: deepestTone.g, b: deepestTone.b)

        var toned: [AmbientPalette.RGB] = []
        toned.reserveCapacity(9)

        for idx in 0..<9 {
            var base = cellColors[idx]
            switch idx {
            case 0, 8:
                base = blend(base, vibrantA, amount: 0.26)
                toned.append(toneForAmbient(base, minBrightness: 0.24, maxBrightness: 0.68, satBoost: 1.32))
            case 2, 6:
                base = blend(base, vibrantB, amount: 0.24)
                toned.append(toneForAmbient(base, minBrightness: 0.22, maxBrightness: 0.64, satBoost: 1.28))
            case 4:
                // Center pocket stays richer and slightly deeper so album shadow & lyrics pop.
                base = blend(base, deepAnchor, amount: 0.35)
                toned.append(toneForAmbient(base, minBrightness: 0.13, maxBrightness: 0.44, satBoost: 1.22))
            case 1, 7:
                base = blend(base, deepAnchor, amount: 0.18)
                toned.append(toneForAmbient(base, minBrightness: 0.16, maxBrightness: 0.52, satBoost: 1.24))
            default:
                toned.append(toneForAmbient(base, minBrightness: 0.20, maxBrightness: 0.60, satBoost: 1.26))
            }
        }

        return AmbientPalette(vertices: toned)
    }

    private static func blend(_ a: AmbientPalette.RGB, _ b: AmbientPalette.RGB, amount: Double) -> AmbientPalette.RGB {
        AmbientPalette.RGB(
            r: a.r + (b.r - a.r) * amount,
            g: a.g + (b.g - a.g) * amount,
            b: a.b + (b.b - a.b) * amount
        )
    }

    private static func toneForAmbient(
        _ rgb: AmbientPalette.RGB,
        minBrightness: Double,
        maxBrightness: Double,
        satBoost: Double
    ) -> AmbientPalette.RGB {
        var (h, s, v) = rgbToHSV(r: rgb.r, g: rgb.g, b: rgb.b)
        if s > 0.04 {
            s = min(max(s * satBoost, 0.20), 0.90)
        } else {
            s = min(s * 1.15, 0.14)
        }
        // Perceptual luminance cap: bright yellows/cyans feel brighter than blues at identical V.
        let lum = 0.299 * rgb.r + 0.587 * rgb.g + 0.114 * rgb.b
        let adjustedMax = lum > 0.72 ? maxBrightness * 0.84 : maxBrightness
        v = min(max(v, minBrightness), adjustedMax)

        let (r, g, b) = hsvToRGB(h: h, s: s, v: v)
        return AmbientPalette.RGB(r: r, g: g, b: b)
    }

    private static func rgbToHSV(r: Double, g: Double, b: Double) -> (Double, Double, Double) {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC
        let v = maxC
        let s = maxC > 0.0001 ? delta / maxC : 0
        var h = 0.0
        if delta > 0.0001 {
            if maxC == r {
                h = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxC == g {
                h = ((b - r) / delta) + 2.0
            } else {
                h = ((r - g) / delta) + 4.0
            }
            h /= 6.0
            if h < 0 { h += 1.0 }
        }
        return (h, s, v)
    }

    private static func hsvToRGB(h: Double, s: Double, v: Double) -> (Double, Double, Double) {
        if s <= 0.0001 { return (v, v, v) }
        let sector = h * 6.0
        let i = Int(floor(sector)) % 6
        let f = sector - floor(sector)
        let p = v * (1.0 - s)
        let q = v * (1.0 - s * f)
        let t = v * (1.0 - s * (1.0 - f))
        switch i {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }
}

/// Living Apple Music-inspired fluid ambient artwork backdrop combining a 3×3 Metal-accelerated
/// animated `MeshGradient`, an off-thread pre-blurred artwork color bloom, and a subtle protective veil.
struct AmbientArtworkBackdrop: View {
    let artworkURL: URL?
    let isPlaying: Bool
    var topCornerRadius: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var palette: AmbientPalette = .fallback
    @State private var blurredAura: UIImage?

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: topCornerRadius,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: topCornerRadius,
            style: .continuous
        )

        Color.clear
            .overlay {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isPlaying || reduceMotion)) { context in
                    let t = reduceMotion ? 0.0 : context.date.timeIntervalSinceReferenceDate
                    ZStack {
                        // Layer 1: Luminous 3×3 animated color mesh mirroring the artwork's spatial palette.
                        MeshGradient(
                            width: 3,
                            height: 3,
                            points: meshPoints(at: t),
                            colors: palette.colors,
                            smoothsColors: true
                        )
                        .animation(.easeInOut(duration: 0.9), value: palette)

                        // Layer 2: Pre-blurred tiny artwork bloom (zero per-frame blur pass!).
                        if let blurredAura {
                            Color.clear
                                .overlay {
                                    Image(uiImage: blurredAura)
                                        .resizable()
                                        .interpolation(.medium)
                                        .scaledToFill()
                                        .scaleEffect(1.38 + 0.05 * sin(t * 0.22))
                                        .rotationEffect(.degrees(sin(t * 0.14) * 8))
                                        .opacity(0.32)
                                }
                                .clipped()
                                .id(artworkURL)
                                .transition(.opacity)
                        }

                        // Layer 3: Gentle translucent legibility veil preserving vivid color saturation.
                        LinearGradient(
                            colors: [
                                Color.black.opacity(0.14),
                                Color.black.opacity(0.18),
                                Color.black.opacity(0.28),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .drawingGroup()
                    .animation(.easeInOut(duration: 0.75), value: artworkURL)
                }
            }
            .clipped()
            .clipShape(shape)
            .ignoresSafeArea()
            .task(id: artworkURL) {
                let (nextPalette, nextAura) = await AmbientPaletteCache.shared.palette(for: artworkURL)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.85)) {
                    palette = nextPalette
                    blurredAura = nextAura
                }
            }
    }

    private func meshPoints(at t: TimeInterval) -> [SIMD2<Float>] {
        let s1 = Float(sin(t * 0.24))
        let c1 = Float(cos(t * 0.19))
        let s2 = Float(sin(t * 0.17 + 1.4))
        let c2 = Float(cos(t * 0.21 + 2.3))

        return [
            SIMD2(0.0, 0.0),
            SIMD2(0.50 + 0.14 * s1, 0.0),
            SIMD2(1.0, 0.0),

            SIMD2(0.0, 0.50 + 0.14 * c1),
            SIMD2(0.50 + 0.17 * s2, 0.50 + 0.17 * c2),
            SIMD2(1.0, 0.50 - 0.14 * s1),

            SIMD2(0.0, 1.0),
            SIMD2(0.50 - 0.14 * c2, 1.0),
            SIMD2(1.0, 1.0),
        ]
    }
}
