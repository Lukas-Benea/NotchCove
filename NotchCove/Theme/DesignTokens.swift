import SwiftUI

/// Design-Tokens: alle Farben, Abstände, Radien und Bewegungen der App.
/// View-Code verwendet ausschließlich diese Werte.
nonisolated enum Tokens {

    /// 8-Punkte-Raster
    nonisolated enum Spacing {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let s: CGFloat = 12
        static let m: CGFloat = 16
        static let l: CGFloat = 24
    }

    nonisolated enum Radius {
        static let closedTop: CGFloat = 6
        static let closedBottom: CGFloat = 14
        static let openTop: CGFloat = 19
        static let openBottom: CGFloat = 24
        static let control: CGFloat = 8
        static let card: CGFloat = 12
    }

    nonisolated enum Size {
        /// Breite der simulierten Notch auf Bildschirmen ohne Notch
        static let simulatedNotchWidth: CGFloat = 200
        /// Fallback, falls die Menüleiste ausgeblendet ist
        static let fallbackMenuBarHeight: CGFloat = 24
        /// Wie stark die Insel beim Darüberfahren anwächst
        static let popGrowth = CGSize(width: 18, height: 5)
        /// Rand um die Insel im Panel (Platz für den Schatten)
        static let shadowPadding: CGFloat = 20
        /// Abstand der schwebenden Insel zum Bildschirmrand
        static let floatingInset: CGFloat = 16
        /// Mindesthöhe der Kopfzeile im geöffneten Zustand
        static let headerMinHeight: CGFloat = 32
        static let iconButton: CGFloat = 28
        /// Zusatzfläche um die Insel, in der sie offen bleibt
        static let hoverSlop: CGFloat = 10
    }

    nonisolated enum Opacity {
        static let secondaryText: Double = 0.58
        static let tertiaryText: Double = 0.36
        static let separator: Double = 0.09
        static let hoverFill: Double = 0.08
        static let selectedFill: Double = 0.14
        static let shadow: Double = 0.35
    }

    nonisolated enum Palette {
        static let black = Color(hex: 0x000000)
        static let chromeTop = Color(hex: 0x1C1C1E)
        static let chromeBottom = Color(hex: 0x2C2C2E)
        static let lightBackground = Color(hex: 0xF5F5F7)
        static let lightText = Color(hex: 0x1D1D1F)
        static let white = Color.white
    }

    nonisolated enum Motion {
        static let hoverOpenDefault: Double = 0.15
        static let closeDelay: Double = 0.18
        static let hapticThrottle: Double = 0.5
        static let contentDelay: Double = 0.07

        static func island(_ style: AnimationStyle, reduceMotion: Bool) -> Animation {
            if reduceMotion { return .easeInOut(duration: 0.18) }
            switch style {
            case .spring: return .spring(response: 0.4, dampingFraction: 0.8)
            case .smooth: return .spring(response: 0.45, dampingFraction: 0.9)
            case .snappy: return .spring(response: 0.32, dampingFraction: 0.86)
            }
        }

        static let hover: Animation = .spring(response: 0.25, dampingFraction: 0.9)
    }
}

extension Color {
    nonisolated init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

extension AccentChoice {
    /// `nil` = System-Akzentfarbe
    var color: Color? {
        switch self {
        case .system: nil
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .graphite: .gray
        }
    }

    var swatch: Color { color ?? .accentColor }
}
