import AppKit
import UniformTypeIdentifiers

/// Fehler/Hinweise, die kurz in der Insel erscheinen (nie als Alert-Fenster).
struct IslandMessage: Equatable, Identifiable {
    let id = UUID()
    var text: String
    var symbol: String = "exclamationmark.circle"
}

/// Alles, was man mit Einträgen der Ablage tun kann.
final class ShelfActions {
    private let store: ShelfStore
    /// Zeigt eine kurze Meldung in der Insel
    var report: (IslandMessage) -> Void = { _ in }

    init(store: ShelfStore) {
        self.store = store
    }

    // MARK: Objekte für Drag, Teilen, Zwischenablage

    /// Was beim Herausziehen / Teilen übergeben wird.
    func pasteboardWriters(for ids: [UUID]) -> [NSPasteboardWriting] {
        ids.compactMap(store.item(withID:)).compactMap(writer(for:))
    }

    func writer(for item: ShelfItem) -> NSPasteboardWriting? {
        switch item.kind {
        case .file, .ownedFile: store.fileURL(for: item) as NSURL?
        case .link: store.webURL(for: item) as NSURL?
        case .text: item.text as NSString?
        }
    }

    func shareItems(for ids: [UUID]) -> [Any] {
        ids.compactMap(store.item(withID:)).compactMap { item -> Any? in
            switch item.kind {
            case .file, .ownedFile: store.fileURL(for: item)
            case .link: store.webURL(for: item)
            case .text: item.text
            }
        }
    }

    // MARK: Öffnen

    func open(_ ids: [UUID]) {
        for item in ids.compactMap(store.item(withID:)) {
            switch item.kind {
            case .file, .ownedFile:
                guard let url = store.fileURL(for: item) else { return reportMissing(item) }
                NSWorkspace.shared.open(url)
            case .link:
                if let url = store.webURL(for: item) { NSWorkspace.shared.open(url) }
            case .text:
                copy([item.id])
            }
        }
    }

    func applications(toOpen id: UUID) -> [URL] {
        guard let item = store.item(withID: id), let url = store.fileURL(for: item) ?? store.webURL(for: item) else { return [] }
        return NSWorkspace.shared.urlsForApplications(toOpen: url)
    }

    func open(_ id: UUID, with app: URL) {
        guard let item = store.item(withID: id), let url = store.fileURL(for: item) ?? store.webURL(for: item) else { return }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    func revealInFinder(_ ids: [UUID]) {
        let urls = ids.compactMap(store.item(withID:)).compactMap(store.fileURL(for:))
        guard !urls.isEmpty else {
            return report(IslandMessage(text: String(localized: "Datei nicht gefunden"), symbol: "questionmark.folder"))
        }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    // MARK: Zwischenablage

    /// Kopiert Einträge. Bilder werden zusätzlich als Bild kopiert,
    /// damit man sie direkt in einen Chat einfügen kann.
    func copy(_ ids: [UUID]) {
        let items = ids.compactMap(store.item(withID:))
        guard !items.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        var objects: [NSPasteboardWriting] = []
        for item in items {
            if let url = store.fileURL(for: item), Self.isImage(url), let image = NSImage(contentsOf: url) {
                objects.append(image)
            }
            if let writer = writer(for: item) { objects.append(writer) }
        }
        pasteboard.writeObjects(objects)
        report(IslandMessage(text: items.count == 1 ? String(localized: "Kopiert") : String(localized: "\(items.count) Objekte kopiert"), symbol: "checkmark.circle"))
    }

    func copyPath(_ ids: [UUID]) {
        let paths = ids.compactMap(store.item(withID:)).compactMap(store.fileURL(for:)).map { $0.path(percentEncoded: false) }
        guard !paths.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
        report(IslandMessage(text: String(localized: "Pfad kopiert"), symbol: "checkmark.circle"))
    }

    // MARK: AirDrop & Teilen

    func airDrop(_ items: [Any]) {
        guard !items.isEmpty else { return }
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: items) else {
            return report(IslandMessage(text: String(localized: "AirDrop ist gerade nicht verfügbar"), symbol: "exclamationmark.circle"))
        }
        NSApp.activate()
        service.perform(withItems: items)
    }

    func share(_ items: [Any], from view: NSView, rect: NSRect) {
        guard !items.isEmpty else { return }
        NSApp.activate()
        NSSharingServicePicker(items: items).show(relativeTo: rect, of: view, preferredEdge: .minY)
    }

    /// Löst Drops (z. B. auf AirDrop/Teilen) in teilbare Objekte auf.
    static func shareableItems(from drafts: [ShelfDraft]) -> [Any] {
        drafts.map { draft -> Any in
            switch draft {
            case .file(let url): return url
            case .link(let url): return url
            case .text(let text): return text
            case .data(let tempFile, let name):
                // vernünftigen Namen geben, die Datei liegt in einem eigenen temporären Ordner
                let named = tempFile.deletingLastPathComponent().appendingPathComponent(ShelfLogic.sanitizedFileName(name))
                if (try? FileManager.default.moveItem(at: tempFile, to: named)) != nil { return named }
                return tempFile
            }
        }
    }

    // MARK: Hilfen

    static func isImage(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType?.conforms(to: .image)) ?? false
    }

    private func reportMissing(_ item: ShelfItem) {
        report(IslandMessage(text: String(localized: "„\(item.title)“ wurde nicht gefunden"), symbol: "questionmark.folder"))
    }
}
