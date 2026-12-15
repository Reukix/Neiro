import SwiftUI

/// Where the player sits in the main window (Settings › Appearance › Style).
enum PlayerStyle: String, CaseIterable, Identifiable {
    case toolbar, bar, sidebar
    var id: Self { self }
    var title: LocalizedStringResource {
        switch self {
        case .toolbar: "Toolbar"
        case .bar: "Floating bar"
        case .sidebar: "Sidebar"
        }
    }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case automatic, light, dark
    var id: Self { self }
    /// Nil follows the system.
    var nsAppearance: NSAppearance? {
        switch self {
        case .automatic: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// Accent: Moon Gold by default, matching Neiro's moonlit cat icon; or the Mac's own / another system color.
enum AccentChoice: String, CaseIterable, Identifiable {
    case system, gold, red, orange, green, blue, purple, graphite
    var id: Self { self }

    /// Warm crescent-moon gold matching Neiro's App Icon: slightly deeper amber in Light Mode for crisp
    /// contrast against light surfaces, luminous moon gold in Dark Mode.
    static let moonGold = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(srgbRed: 0.949, green: 0.757, blue: 0.282, alpha: 1) // #F2C148
            : NSColor(srgbRed: 0.824, green: 0.561, blue: 0.086, alpha: 1) // #D28F16
    })

    var color: Color? {
        switch self {
        case .system: nil
        case .gold: Self.moonGold
        case .red: .red
        case .orange: .orange
        case .green: .green
        case .blue: .blue
        case .purple: .purple
        case .graphite: .gray
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .gold: "Moon Gold"
        case .red: "Red"
        case .orange: "Orange"
        case .green: "Green"
        case .blue: "Blue"
        case .purple: "Purple"
        case .graphite: "Graphite"
        }
    }

    /// What Neiro tints with: the choice's color, or nil to follow the Mac's accent. With Multicolor
    /// the Mac leaves the accent to each app, and Neiro's own is Moon Gold.
    var tint: Color? { tint(macIsMulticolor: Self.macIsMulticolor) }

    func tint(macIsMulticolor: Bool) -> Color? {
        self == .system && macIsMulticolor ? Self.moonGold : color
    }

    /// Multicolor is no `AppleAccentColor` in the global domain (AppKit then reports no user accent,
    /// -2); a color stores its number, -1 for Graphite to 6 for Pink. Read through `standard`,
    /// whose search list ends in the global domain.
    static var macIsMulticolor: Bool { UserDefaults.standard.object(forKey: "AppleAccentColor") == nil }
}

extension CrossfadeSettings {
    private static let key = "crossfade"

    static var saved: CrossfadeSettings {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? .init()
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}

/// Our own floating surfaces (player bar, sidebar card): Liquid Glass (on macOS 15, a material), or a
/// solid window-colored fill when it's switched off in Settings or Reduce Transparency is on.
struct PlayerSurface: ViewModifier {
    let cornerRadius: CGFloat
    @AppStorage("liquidGlass") private var liquidGlass = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        let glass = liquidGlass && !reduceTransparency
        if #available(macOS 26, *), glass {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(glass ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.windowBackground), in: shape)
                .overlay { shape.strokeBorder(.separator) }
                .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        }
    }
}

extension CrossfadeSettings {
    /// The length, 0 while crossfade is off: one value for a picker with Off among its lengths.
    var lengthOrOff: Double {
        get { enabled ? length : 0 }
        set {
            enabled = newValue > 0
            if newValue > 0 { length = newValue }
        }
    }
}
