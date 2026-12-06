import SwiftUI

extension View {
    /// A frosted glass panel. Uses Liquid Glass on iOS 26, and a thin material
    /// with a fine light edge on earlier versions.
    func glassCard(cornerRadius: CGFloat = 16, tint: Color? = nil) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, tint: tint))
    }

    /// A Liquid Glass button on iOS 26; a plain bordered button on earlier versions.
    @ViewBuilder func glassButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}

private struct GlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous) }

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(tint.map { Glass.regular.tint($0) } ?? .regular, in: shape)
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint { shape.fill(tint) }
                    }
                }
                .overlay { shape.strokeBorder(.white.opacity(0.22), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        }
    }
}

extension Color {
    /// Tint for the controls bars, so they look frosted gray even over black.
    static let barTint = Color(.systemGray3).opacity(0.35)

    /// The app's background: white in light mode, and a very dark gray rather than
    /// black in dark mode, so glass controls have something to show through.
    static let appBackground = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.075, alpha: 1) : .systemBackground
    })
    /// The same for grouped lists, which are light gray in light mode.
    static let appGroupedBackground = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.075, alpha: 1) : .systemGroupedBackground
    })
}

extension View {
    /// Puts the app's background behind a screen. `grouped` is for lists and forms.
    func appBackground(grouped: Bool = false) -> some View {
        self.scrollContentBackground(grouped ? .hidden : .automatic)
            .background(grouped ? Color.appGroupedBackground : Color.appBackground)
    }
}
