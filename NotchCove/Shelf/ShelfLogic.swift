import Foundation
import UniformTypeIdentifiers

/// Reine Logik der Ablage (ohne UI, ohne Dateisystem-Seiteneffekte) – testbar.
nonisolated enum ShelfLogic {

    /// Was aus einem gezogenen Objekt geladen wird, in dieser Reihenfolge:
    /// Datei-URL → URL (Datei oder Web) → Text → Bild → rohe Daten.
    enum Preference: Equatable {
        case fileURL
        case url
        case text
        case image(UTType)
        case data(UTType)
    }

    static func preference(for typeIdentifiers: [String]) -> Preference? {
        let types = typeIdentifiers.compactMap(UTType.init)
        if types.contains(where: { $0.conforms(to: .fileURL) }) { return .fileURL }
        if types.contains(where: { $0.conforms(to: .url) }) { return .url }
        if types.contains(where: { $0.conforms(to: .plainText) }) { return .text }
        if let image = types.first(where: { $0.conforms(to: .image) }) { return .image(image) }
        if let data = types.first(where: { $0.conforms(to: .data) }) { return .data(data) }
        return nil
    }

    /// Text, der nur aus einem Web-Link besteht, wird als Link abgelegt.
    static func webURL(fromText text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace),
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host() != nil
        else { return nil }
        return url
    }

    /// Kurzer Titel für Text-Einträge: erste nicht-leere Zeile, gekürzt.
    static func title(forText text: String, limit: Int = 60) -> String {
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        guard line.count > limit else { return line.isEmpty ? String(localized: "Text") : line }
        return String(line.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    static func title(forLink url: URL) -> String {
        var host = url.host() ?? url.absoluteString
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// Eindeutiger Dateiname wie im Finder: `Bild.png`, `Bild 2.png`, `Bild 3.png` …
    static func uniqueFileName(_ name: String, existing: Set<String>) -> String {
        guard existing.contains(name) else { return name }
        let ext = (name as NSString).pathExtension
        var base = (name as NSString).deletingPathExtension
        // „Bild 2“ → weiterzählen statt „Bild 2 2“
        var counter = 2
        if let space = base.lastIndex(of: " "),
           let number = Int(base[base.index(after: space)...]), number >= 2 {
            counter = number + 1
            base = String(base[..<space])
        }
        while true {
            let candidate = ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)"
            if !existing.contains(candidate) { return candidate }
            counter += 1
        }
    }

    /// Ungültige Zeichen aus Dateinamen entfernen.
    static func sanitizedFileName(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? String(localized: "Objekt") : String(cleaned.prefix(120))
    }

    /// Einträge, die nach der Aufräum-Regel entfernt werden sollen.
    static func expiredIDs(_ items: [(id: UUID, createdAt: Date)], policy: ShelfCleanupPolicy, now: Date) -> [UUID] {
        guard let lifetime = policy.lifetime else { return [] }
        return items.filter { now.timeIntervalSince($0.createdAt) >= lifetime }.map(\.id)
    }

    /// Sortierwert zwischen zwei Nachbarn (für Umsortieren ohne alles neu zu nummerieren).
    static func sortIndex(between lower: Double?, and upper: Double?) -> Double {
        switch (lower, upper) {
        case let (l?, u?): (l + u) / 2
        case let (l?, nil): l + 1
        case let (nil, u?): u - 1
        case (nil, nil): 0
        }
    }
}

nonisolated enum ShelfCleanupPolicy: String, CaseIterable, Identifiable, Codable {
    case never, oneDay, sevenDays, thirtyDays
    var id: String { rawValue }

    var title: String {
        switch self {
        case .never: String(localized: "Nie")
        case .oneDay: String(localized: "Nach 1 Tag")
        case .sevenDays: String(localized: "Nach 7 Tagen")
        case .thirtyDays: String(localized: "Nach 30 Tagen")
        }
    }

    var lifetime: TimeInterval? {
        switch self {
        case .never: nil
        case .oneDay: 86_400
        case .sevenDays: 7 * 86_400
        case .thirtyDays: 30 * 86_400
        }
    }
}
