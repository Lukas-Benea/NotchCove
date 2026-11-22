import Foundation
import SwiftData

@Model
final class ClipEntry {
    @Attribute(.unique) var id: UUID
    /// Zum ersten Mal kopiert
    var createdAt: Date
    /// Zuletzt kopiert oder benutzt – bestimmt die Reihenfolge
    var lastUsedAt: Date
    var kindRaw: String
    var formatRaw: String
    /// Reiner Text (bei Link: URL, bei Farbe: HEX, bei Dateien: Pfade zeilenweise)
    var text: String?
    @Attribute(.externalStorage) var rtfData: Data?
    /// PNG in `Application Support/NotchCove/Clipboard/`
    var imageFileName: String?
    var sourceBundleID: String?
    var sourceAppName: String?
    var fingerprint: String
    var isPinned: Bool
    var pinnedAt: Date?
    var pasteCount: Int

    init(kind: ClipKind, format: TextFormat, text: String?, fingerprint: String) {
        id = UUID()
        createdAt = .now
        lastUsedAt = .now
        kindRaw = kind.rawValue
        formatRaw = format.rawValue
        self.text = text
        self.fingerprint = fingerprint
        isPinned = false
        pasteCount = 0
    }

    var kind: ClipKind { ClipKind(rawValue: kindRaw) ?? .text }
    var format: TextFormat { TextFormat(rawValue: formatRaw) ?? .plain }
    var characterCount: Int { text?.count ?? 0 }
    var filePaths: [String] { kind == .files ? (text ?? "").split(separator: "\n").map(String.init) : [] }
}

@Model
final class ClipSnippet {
    @Attribute(.unique) var id: UUID
    var title: String
    var body: String
    var sortIndex: Double
    var createdAt: Date

    init(title: String, body: String, sortIndex: Double) {
        id = UUID()
        self.title = title
        self.body = body
        self.sortIndex = sortIndex
        createdAt = .now
    }
}

/// Was beim Kopieren aus der Zwischenablage gelesen wurde (noch nicht gespeichert).
struct ClipCapture {
    var kind: ClipKind
    var text: String?
    var rtfData: Data?
    var pngData: Data?
    var sourceBundleID: String?
    var sourceAppName: String?

    var format: TextFormat {
        guard let text, kind == .text || kind == .richText || kind == .link else { return .plain }
        return ClipboardLogic.detectFormat(text)
    }

    var fingerprint: String {
        let extra = pngData.map { "png:\($0.count):\($0.prefix(64).base64EncodedString())" }
        return ClipboardLogic.fingerprint(kind: kind, text: text, extra: extra)
    }
}
