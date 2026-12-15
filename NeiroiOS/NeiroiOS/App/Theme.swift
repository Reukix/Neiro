import CoreImage
import SwiftUI
import UIKit

enum NeiroTheme {
    /// Signature Neiro Moon Gold: crisp amber in Light Mode, luminous crescent gold in Dark Mode.
    static let moonGold = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.949, green: 0.757, blue: 0.282, alpha: 1) // #F2C148
            : UIColor(red: 0.824, green: 0.561, blue: 0.086, alpha: 1) // #D28F16
    })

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
        // Keep backdrop rich and legible behind white lyrics text.
        return Color(red: max(0.08, r * 0.65), green: max(0.08, g * 0.65), blue: max(0.10, b * 0.65))
    }
}

/// Animated three-bar playback indicator overlaid on the currently playing song's cover.
struct EqualizerBars: View {
    var isPlaying: Bool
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
        .foregroundStyle(NeiroTheme.moonGold)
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
