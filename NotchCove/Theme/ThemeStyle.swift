import SwiftUI

/// Ein aufgelöstes Theme: konkrete Farben für den geöffneten Zustand.
struct ThemeStyle: Equatable {
    enum Surface: Equatable { case black, chrome, light, glass }

    let surface: Surface
    let colorScheme: ColorScheme
    let accent: Color

    static func resolve(_ theme: NotchTheme, accent: AccentChoice, system: ColorScheme) -> ThemeStyle {
        let surface: Surface = switch theme {
        case .black: .black
        case .chrome: .chrome
        case .light: .light
        case .glass: .glass
        case .automatic: system == .dark ? .black : .light
        }
        let scheme: ColorScheme = switch surface {
        case .black, .chrome: .dark
        case .light: .light
        case .glass: system
        }
        return ThemeStyle(surface: surface, colorScheme: scheme, accent: accent.swatch)
    }

    private var ink: Color { colorScheme == .dark ? Tokens.Palette.white : Tokens.Palette.lightText }

    var primaryText: Color { ink }
    var secondaryText: Color { ink.opacity(Tokens.Opacity.secondaryText) }
    var tertiaryText: Color { ink.opacity(Tokens.Opacity.tertiaryText) }
    var separator: Color { ink.opacity(Tokens.Opacity.separator) }
    var hoverFill: Color { ink.opacity(Tokens.Opacity.hoverFill) }
    var selectedFill: Color { ink.opacity(Tokens.Opacity.selectedFill) }
}

extension EnvironmentValues {
    @Entry var themeStyle = ThemeStyle(surface: .black, colorScheme: .dark, accent: .accentColor)
}

// MARK: - Hintergrund der Insel

/// Zeichnet die Fläche der Insel. Geschlossen ist sie immer schwarz,
/// geöffnet bekommt sie das gewählte Theme.
struct IslandBackground<S: Shape>: View {
    let style: ThemeStyle
    let shape: S
    let isOpen: Bool
    let opacity: Double

    var body: some View {
        ZStack {
            surface
                .opacity(isOpen ? opacity : 0)
            Tokens.Palette.black
                .opacity(isOpen ? 0 : 1)
        }
    }

    @ViewBuilder private var surface: some View {
        switch style.surface {
        case .black:
            Tokens.Palette.black
        case .chrome:
            LinearGradient(
                colors: [Tokens.Palette.chromeTop, Tokens.Palette.chromeBottom],
                startPoint: .top, endPoint: .bottom
            )
            .overlay(alignment: .top) {
                // feine Lichtkante wie bei gebürstetem Aluminium
                Rectangle()
                    .fill(Tokens.Palette.white.opacity(0.12))
                    .frame(height: 0.5)
            }
        case .light:
            Tokens.Palette.lightBackground
        case .glass:
            GlassSurface(shape: shape)
        }
    }
}

private struct GlassSurface<S: Shape>: View {
    let shape: S

    var body: some View {
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            VisualEffectBackground(material: .hudWindow)
        }
    }
}

/// `NSVisualEffectView` als Ersatz für Liquid Glass vor macOS 26.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}
