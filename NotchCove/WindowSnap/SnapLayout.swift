import CoreGraphics
import Foundation

/// Rechteck in Anteilen (0…1) des nutzbaren Bildschirms, Ursprung oben links.
nonisolated struct UnitRect: Hashable, Codable {
    var x: Double, y: Double, width: Double, height: Double

    static let full = UnitRect(x: 0, y: 0, width: 1, height: 1)
}

/// Eine Kachel der Snap-Leiste.
nonisolated struct SnapLayout: Identifiable, Hashable {
    enum Target: Hashable {
        case area(UnitRect)
        /// Fenster auf den nächsten Bildschirm (gleiche relative Lage)
        case nextScreen
    }

    var id: String
    var title: String
    var target: Target

    var unitRect: UnitRect? {
        if case .area(let rect) = target { return rect }
        return nil
    }

    private static func area(_ id: String, _ title: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> SnapLayout {
        SnapLayout(id: id, title: title, target: .area(UnitRect(x: x, y: y, width: w, height: h)))
    }

    static let leftHalf = area("leftHalf", String(localized: "Linke Hälfte"), 0, 0, 0.5, 1)
    static let rightHalf = area("rightHalf", String(localized: "Rechte Hälfte"), 0.5, 0, 0.5, 1)
    static let topHalf = area("topHalf", String(localized: "Obere Hälfte"), 0, 0, 1, 0.5)
    static let bottomHalf = area("bottomHalf", String(localized: "Untere Hälfte"), 0, 0.5, 1, 0.5)
    static let leftThird = area("leftThird", String(localized: "Linkes Drittel"), 0, 0, 1.0 / 3, 1)
    static let centerThird = area("centerThird", String(localized: "Mittleres Drittel"), 1.0 / 3, 0, 1.0 / 3, 1)
    static let rightThird = area("rightThird", String(localized: "Rechtes Drittel"), 2.0 / 3, 0, 1.0 / 3, 1)
    static let leftTwoThirds = area("leftTwoThirds", String(localized: "Linke zwei Drittel"), 0, 0, 2.0 / 3, 1)
    static let rightTwoThirds = area("rightTwoThirds", String(localized: "Rechte zwei Drittel"), 1.0 / 3, 0, 2.0 / 3, 1)
    static let topLeft = area("topLeft", String(localized: "Oben links"), 0, 0, 0.5, 0.5)
    static let topRight = area("topRight", String(localized: "Oben rechts"), 0.5, 0, 0.5, 0.5)
    static let bottomLeft = area("bottomLeft", String(localized: "Unten links"), 0, 0.5, 0.5, 0.5)
    static let bottomRight = area("bottomRight", String(localized: "Unten rechts"), 0.5, 0.5, 0.5, 0.5)
    static let center = area("center", String(localized: "Mitte"), 0.15, 0.1, 0.7, 0.8)
    static let maximize = area("maximize", String(localized: "Maximieren"), 0, 0, 1, 1)
    static let nextScreen = SnapLayout(id: "nextScreen", title: String(localized: "Anderer Bildschirm"), target: .nextScreen)

    /// Gruppen für die Leiste (Reihen)
    static let groups: [[SnapLayout]] = [
        [leftHalf, rightHalf, topHalf, bottomHalf, maximize, center],
        [leftThird, centerThird, rightThird, leftTwoThirds, rightTwoThirds],
        [topLeft, topRight, bottomLeft, bottomRight],
    ]

    static var builtIns: [SnapLayout] { groups.flatMap { $0 } + [nextScreen] }
}

/// Eine Layout-Karte wie bei Windows 11: mehrere Zonen, jede Zone ist ein Ziel.
nonisolated struct SnapLayoutGroup: Identifiable, Hashable {
    let id: String
    /// Zonen mit eindeutigen IDs (`gruppe.layout`), damit dieselbe Hälfte in mehreren Karten vorkommen kann
    let zones: [SnapLayout]

    init(id: String, layouts: [SnapLayout], prefixIDs: Bool = true) {
        self.id = id
        zones = layouts.map { layout in
            prefixIDs ? SnapLayout(id: "\(id).\(layout.id)", title: layout.title, target: layout.target) : layout
        }
    }

    /// Die Layouts von Windows 11: Hälften, ⅔ + ⅓, Drittel, Hälfte + zwei Viertel, Viertel – dazu Maximieren.
    static let windows11: [SnapLayoutGroup] = [
        SnapLayoutGroup(id: "halves", layouts: [SnapLayout.leftHalf, .rightHalf]),
        SnapLayoutGroup(id: "twoThirds", layouts: [SnapLayout.leftTwoThirds, .rightThird]),
        SnapLayoutGroup(id: "thirds", layouts: [SnapLayout.leftThird, .centerThird, .rightThird]),
        SnapLayoutGroup(id: "halfQuarters", layouts: [SnapLayout.leftHalf, .topRight, .bottomRight]),
        SnapLayoutGroup(id: "quarters", layouts: [SnapLayout.topLeft, .topRight, .bottomLeft, .bottomRight]),
        SnapLayoutGroup(id: "maximize", layouts: [SnapLayout.maximize]),
    ]

    /// Karten für die Leiste: Windows-11-Layouts plus eigene Zonen (falls angelegt)
    static func barGroups(custom: [CustomSnapZone]) -> [SnapLayoutGroup] {
        custom.isEmpty ? windows11 : windows11 + [SnapLayoutGroup(id: "custom", layouts: custom.map(\.layout), prefixIDs: false)]
    }
}

/// Selbst gezeichnete Zone (Raster 6 × 4).
nonisolated struct CustomSnapZone: Identifiable, Hashable, Codable {
    static let columns = 6
    static let rows = 4

    var id = UUID()
    var name: String
    var column: Int
    var row: Int
    var columnSpan: Int
    var rowSpan: Int

    var unitRect: UnitRect {
        UnitRect(x: Double(column) / Double(Self.columns), y: Double(row) / Double(Self.rows),
                 width: Double(columnSpan) / Double(Self.columns), height: Double(rowSpan) / Double(Self.rows))
    }

    var layout: SnapLayout {
        SnapLayout(id: "custom.\(id.uuidString)", title: name, target: .area(unitRect))
    }

    /// Zone aus zwei Rasterzellen (Start/Ende einer Auswahl).
    static func from(start: (column: Int, row: Int), end: (column: Int, row: Int), name: String) -> CustomSnapZone {
        let c0 = min(max(min(start.column, end.column), 0), columns - 1)
        let c1 = min(max(max(start.column, end.column), 0), columns - 1)
        let r0 = min(max(min(start.row, end.row), 0), rows - 1)
        let r1 = min(max(max(start.row, end.row), 0), rows - 1)
        return CustomSnapZone(name: name, column: c0, row: r0, columnSpan: c1 - c0 + 1, rowSpan: r1 - r0 + 1)
    }
}

/// Reine Fenster-Geometrie – testbar.
nonisolated enum SnapGeometry {

    /// Zielrahmen in AppKit-Koordinaten (Ursprung unten links) innerhalb von `visibleFrame`.
    static func frame(for unit: UnitRect, in visible: CGRect, gap: CGFloat = 0) -> CGRect {
        let width = visible.width * unit.width
        let height = visible.height * unit.height
        let x = visible.minX + visible.width * unit.x
        let top = visible.maxY - visible.height * unit.y
        let rect = CGRect(x: x, y: top - height, width: width, height: height).integral
        return gap > 0 ? rect.insetBy(dx: gap / 2, dy: gap / 2) : rect
    }

    /// AppKit (unten links) ↔ Accessibility (oben links, bezogen auf den Hauptbildschirm).
    static func toAX(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    static func fromAX(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    static func toAX(point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    /// Größer/Kleiner um `factor` (z. B. 0.1 = +10 %), zentriert, im Bildschirm gehalten.
    static func resized(_ frame: CGRect, by factor: CGFloat, within visible: CGRect,
                        minimum: CGSize = CGSize(width: 320, height: 200)) -> CGRect {
        let width = min(max(frame.width * (1 + factor), minimum.width), visible.width)
        let height = min(max(frame.height * (1 + factor), minimum.height), visible.height)
        let rect = CGRect(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height)
        return clamp(rect, to: visible).integral
    }

    static func centered(_ frame: CGRect, in visible: CGRect) -> CGRect {
        let size = CGSize(width: min(frame.width, visible.width), height: min(frame.height, visible.height))
        return CGRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                      width: size.width, height: size.height).integral
    }

    /// Gleiche relative Lage und Größe auf einem anderen Bildschirm.
    static func moved(_ frame: CGRect, from source: CGRect, to target: CGRect) -> CGRect {
        guard source.width > 0, source.height > 0 else { return frame }
        let unit = UnitRect(x: (frame.minX - source.minX) / source.width,
                            y: (source.maxY - frame.maxY) / source.height,
                            width: frame.width / source.width,
                            height: frame.height / source.height)
        return clamp(self.frame(for: unit, in: target), to: target)
    }

    static func clamp(_ rect: CGRect, to bounds: CGRect) -> CGRect {
        var result = rect
        result.size.width = min(result.width, bounds.width)
        result.size.height = min(result.height, bounds.height)
        result.origin.x = min(max(result.minX, bounds.minX), bounds.maxX - result.width)
        result.origin.y = min(max(result.minY, bounds.minY), bounds.maxY - result.height)
        return result
    }

    /// Bereich an der Notch, in dem ein Fenster-Drag die Kachel-Leiste öffnet.
    static func activationZone(island: CGRect, screen: CGRect, menuBarHeight: CGFloat) -> CGRect {
        let width = max(island.width, 360)
        let height = menuBarHeight + 24
        return CGRect(x: island.midX - width / 2, y: screen.maxY - height, width: width, height: height)
    }
}
