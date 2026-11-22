import Foundation
import SwiftData

enum ShelfItemKind: String, Codable {
    /// Verweis auf eine Datei irgendwo auf dem Mac (Bookmark, nicht kopiert)
    case file
    /// Datei, die NotchCove selbst angelegt hat (Bild aus dem Browser, rohe Daten)
    case ownedFile
    /// Web-Link
    case link
    /// Reiner Text
    case text
}

@Model
final class ShelfItem {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var kindRaw: String
    /// Anzeigename (Dateiname, Link-Host oder Textanfang)
    var title: String
    /// Bookmark-Daten für `.file`; findet die Datei auch nach dem Verschieben wieder
    var bookmark: Data?
    /// Dateiname in `Application Support/NotchCove/Shelf/` für `.ownedFile`
    var storedFileName: String?
    var urlString: String?
    var text: String?
    var tabID: UUID?
    var sortIndex: Double

    init(kind: ShelfItemKind, title: String, tabID: UUID?, sortIndex: Double) {
        id = UUID()
        createdAt = .now
        kindRaw = kind.rawValue
        self.title = title
        self.tabID = tabID
        self.sortIndex = sortIndex
    }

    var kind: ShelfItemKind { ShelfItemKind(rawValue: kindRaw) ?? .text }
}

@Model
final class ShelfTab {
    @Attribute(.unique) var id: UUID
    var name: String
    var sortIndex: Double

    init(name: String, sortIndex: Double) {
        id = UUID()
        self.name = name
        self.sortIndex = sortIndex
    }
}
