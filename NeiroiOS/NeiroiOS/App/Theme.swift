import CoreImage
import Observation
import SwiftUI
import UIKit

/// Built-in accent color presets plus arbitrary user-picked custom color.
enum ThemePreset: String, CaseIterable, Identifiable {
    case appleRed
    case moonGold
    case coralOrange
    case oceanBlue
    case irisPurple
    case emeraldGreen
    case sakuraPink
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .appleRed: String(localized: "Apple Red")
        case .moonGold: String(localized: "Moon Gold")
        case .coralOrange: String(localized: "Coral Orange")
        case .oceanBlue: String(localized: "Ocean Blue")
        case .irisPurple: String(localized: "Iris Purple")
        case .emeraldGreen: String(localized: "Emerald Green")
        case .sakuraPink: String(localized: "Sakura Pink")
        case .custom: String(localized: "Custom")
        }
    }

    var swatchColor: Color {
        Color(uiColor: uiColor(customRGBA: nil))
    }

    func uiColor(customRGBA: [Double]?) -> UIColor {
        switch self {
        case .appleRed:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.980, green: 0.141, blue: 0.235, alpha: 1) // #FA243C
                    : UIColor(red: 0.902, green: 0.118, blue: 0.220, alpha: 1) // #E61E38
            }
        case .moonGold:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.949, green: 0.757, blue: 0.282, alpha: 1) // #F2C148
                    : UIColor(red: 0.824, green: 0.561, blue: 0.086, alpha: 1) // #D28F16
            }
        case .coralOrange:
            return UIColor(red: 1.000, green: 0.420, blue: 0.208, alpha: 1)
        case .oceanBlue:
            return UIColor(red: 0.039, green: 0.518, blue: 1.000, alpha: 1)
        case .irisPurple:
            return UIColor(red: 0.686, green: 0.322, blue: 0.871, alpha: 1)
        case .emeraldGreen:
            return UIColor(red: 0.188, green: 0.820, blue: 0.345, alpha: 1)
        case .sakuraPink:
            return UIColor(red: 1.000, green: 0.310, blue: 0.545, alpha: 1)
        case .custom:
            if let rgba = customRGBA, rgba.count >= 3 {
                return UIColor(red: rgba[0], green: rgba[1], blue: rgba[2], alpha: 1)
            }
            return ThemePreset.appleRed.uiColor(customRGBA: nil)
        }
    }
}

/// Persisted reactive theme accent store, defaulting to Apple Music crimson red and supporting
/// presets or any user-selected custom color.
@MainActor @Observable
final class ThemeStore {
    private static let presetKey = "neiro.ios.themePreset"
    private static let customColorKey = "neiro.ios.customAccentRGB"

    var preset: ThemePreset {
        didSet { UserDefaults.standard.set(preset.rawValue, forKey: Self.presetKey) }
    }

    var customRGB: [Double] {
        didSet { UserDefaults.standard.set(customRGB, forKey: Self.customColorKey) }
    }

    init() {
        let defaults = UserDefaults.standard
        self.preset = defaults.string(forKey: Self.presetKey)
            .flatMap(ThemePreset.init) ?? .appleRed
        if let saved = defaults.array(forKey: Self.customColorKey) as? [Double], saved.count >= 3 {
            self.customRGB = Array(saved.prefix(3))
        } else {
            self.customRGB = [0.980, 0.141, 0.235]
        }
    }

    var accentUIColor: UIColor {
        preset.uiColor(customRGBA: customRGB)
    }

    var accent: Color {
        Color(uiColor: accentUIColor)
    }

    var customColor: Color {
        get {
            Color(red: customRGB[0], green: customRGB[1], blue: customRGB[2])
        }
        set {
            let ui = UIColor(newValue)
            var r: CGFloat = 0.98, g: CGFloat = 0.14, b: CGFloat = 0.24, a: CGFloat = 1
            if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
                customRGB = [Double(r), Double(g), Double(b)]
                preset = .custom
            }
        }
    }

    /// High-contrast foreground text/icon color placed on top of `accent` pills and buttons.
    var onAccent: Color {
        var r: CGFloat = 0.98, g: CGFloat = 0.14, b: CGFloat = 0.24, a: CGFloat = 1
        let resolved = accentUIColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        let luminance = 0.299 * r + 0.587 * g + 0.114 * b
        return luminance > 0.65 ? .black : .white
    }
}

enum NeiroTheme {
    static let deepBackdrop = Color(red: 0.06, green: 0.06, blue: 0.08)

    static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }

    /// Samples the average color of an album cover for Now Playing's ambient backdrop.
    static func dominantColor(from url: URL?) async -> Color {
        guard let url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let uiImage = UIImage(data: data),
              let ciImage = CIImage(image: uiImage) else {
            return Color(red: 0.14, green: 0.13, blue: 0.18)
        }
        let extent = ciImage.extent
        let filter = CIFilter(
            name: "CIAreaAverage",
            parameters: [
                kCIInputImageKey: ciImage,
                kCIInputExtentKey: CIVector(cgRect: extent),
            ]
        )
        guard let output = filter?.outputImage else {
            return Color(red: 0.14, green: 0.13, blue: 0.18)
        }
        var bitmap = [UInt8](repeating: 0, count: 4)
        let context = CIContext(options: [.workingColorSpace: kCFNull as Any])
        context.render(
            output,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: nil
        )
        let r = Double(bitmap[0]) / 255.0
        let g = Double(bitmap[1]) / 255.0
        let b = Double(bitmap[2]) / 255.0
        return Color(red: max(0.08, r * 0.65), green: max(0.08, g * 0.65), blue: max(0.10, b * 0.65))
    }
}

/// Animated three-bar playback indicator overlaid on the currently playing song's cover.
struct EqualizerBars: View {
    var isPlaying: Bool
    @Environment(ThemeStore.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !isPlaying || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2.5) {
                ForEach(0..<3, id: \.self) { bar in
                    RoundedRectangle(cornerRadius: 1.5)
                        .frame(
                            width: 3,
                            height: isPlaying && !reduceMotion
                                ? 5 + 9 * (0.5 + 0.5 * sin(t * 7.8 + Double(bar) * 2.1))
                                : 5 + 2.5 * Double(bar % 2 + 1)
                        )
                }
            }
            .frame(height: 14, alignment: .bottom)
        }
        .foregroundStyle(theme.accent)
    }
}

extension ToolbarContent {
    /// Removes iOS 26/27's automatic circular Liquid Glass platter around custom circular toolbar items
    /// like the user's profile avatar so it doesn't render a double circle.
    @ToolbarContentBuilder
    func hideSharedGlassBackground() -> some ToolbarContent {
        if #available(iOS 26, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
