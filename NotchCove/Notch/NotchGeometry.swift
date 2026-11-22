import CoreGraphics

/// Reine Geometrie-Logik (ohne AppKit), damit sie testbar ist.
/// Alle Rechtecke in AppKit-Koordinaten (Ursprung unten links).
struct ScreenMetrics: Equatable {
    var frame: CGRect
    var visibleFrame: CGRect
    var safeAreaTop: CGFloat
    var auxiliaryTopLeftWidth: CGFloat?
    var auxiliaryTopRightWidth: CGFloat?
}

enum IslandAlignment: Equatable {
    case center, leading, trailing
}

enum NotchGeometry {

    struct Notch: Equatable {
        var size: CGSize
        var isPhysical: Bool
    }

    /// Größe der echten Notch oder einer simulierten auf Bildschirmen ohne Notch.
    static func notch(for screen: ScreenMetrics) -> Notch {
        if let left = screen.auxiliaryTopLeftWidth,
           let right = screen.auxiliaryTopRightWidth,
           screen.safeAreaTop > 0 {
            let width = screen.frame.width - left - right
            if width > 0 {
                return Notch(size: CGSize(width: width, height: screen.safeAreaTop), isPhysical: true)
            }
        }
        return Notch(
            size: CGSize(width: Tokens.Size.simulatedNotchWidth, height: menuBarHeight(for: screen)),
            isPhysical: false
        )
    }

    static func menuBarHeight(for screen: ScreenMetrics) -> CGFloat {
        let height = screen.frame.maxY - screen.visibleFrame.maxY
        return height > 0 ? height : Tokens.Size.fallbackMenuBarHeight
    }

    /// Bildschirme mit echter Notch nutzen immer die Mitte.
    static func alignment(for position: FloatingPosition, hasPhysicalNotch: Bool) -> IslandAlignment {
        guard !hasPhysicalNotch else { return .center }
        switch position {
        case .center: return .center
        case .left: return .leading
        case .right: return .trailing
        }
    }

    /// Das Panel ist immer so groß wie der geöffnete Zustand plus Schattenrand.
    static func panelFrame(screen: CGRect, openSize: CGSize, alignment: IslandAlignment) -> CGRect {
        let pad = Tokens.Size.shadowPadding
        let size = CGSize(width: openSize.width + pad * 2, height: openSize.height + pad)
        let x: CGFloat = switch alignment {
        case .center: screen.midX - size.width / 2
        case .leading: screen.minX + Tokens.Size.floatingInset - pad
        case .trailing: screen.maxX - Tokens.Size.floatingInset + pad - size.width
        }
        return CGRect(x: x.rounded(), y: screen.maxY - size.height, width: size.width, height: size.height)
    }

    /// Sichtbare Fläche der Insel (für Hit-Testing und Hover) in Bildschirmkoordinaten.
    static func islandRect(panel: CGRect, islandSize: CGSize, alignment: IslandAlignment) -> CGRect {
        let pad = Tokens.Size.shadowPadding
        let x: CGFloat = switch alignment {
        case .center: panel.midX - islandSize.width / 2
        case .leading: panel.minX + pad
        case .trailing: panel.maxX - pad - islandSize.width
        }
        return CGRect(x: x, y: panel.maxY - islandSize.height, width: islandSize.width, height: islandSize.height)
    }

    /// Gesamtbreite der geschlossenen Form: Notch plus die kleinen „Ohren“ oben.
    static func closedSize(notch: CGSize) -> CGSize {
        CGSize(width: notch.width + Tokens.Radius.closedTop * 2, height: notch.height)
    }

    static func poppingSize(notch: CGSize) -> CGSize {
        let closed = closedSize(notch: notch)
        return CGSize(
            width: closed.width + Tokens.Size.popGrowth.width,
            height: closed.height + Tokens.Size.popGrowth.height
        )
    }

    /// Geöffnete Größe – nie schmaler als Notch + Platz für die Kopfzeile.
    static func openSize(width: CGFloat, height: CGFloat, notch: CGSize) -> CGSize {
        let minWidth = notch.width + 2 * (Tokens.Radius.openTop + 120)
        return CGSize(width: max(width, minWidth), height: max(height, notch.height + 100))
    }
}
