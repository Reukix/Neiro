import SwiftUI

/// Something on its way: its grey stand-in with a soft light passing over it, left to right; still under Reduce Motion.
/// The sidebar's playlists and Now Playing's comments shimmer alike. Colour the stand-in after this
/// (`.shimmering().foregroundStyle(.fill.tertiary)`): the light falls on its shapes, however faint they are.
struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweeping = false

    func body(content: Content) -> some View {
        content.overlay {
            if !reduceMotion {
                GeometryReader { box in
                    LinearGradient(colors: [.clear, .white.opacity(0.16), .clear], startPoint: .leading,
                                   endPoint: .trailing)
                        .frame(width: 120)
                        .offset(x: sweeping ? box.size.width : -120)
                }
                .mask { content.foregroundStyle(.white) }
                .onAppear {
                    withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { sweeping = true }
                }
            }
        }
    }
}

extension View {
    func shimmering() -> some View { modifier(Shimmer()) }
}
