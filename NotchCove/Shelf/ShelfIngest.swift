import AppKit
import UniformTypeIdentifiers

/// Ein geladenes, noch nicht gespeichertes Objekt aus einem Drag.
nonisolated enum ShelfDraft: Sendable {
    case file(URL)
    case link(URL)
    case text(String)
    /// Temporäre Datei, die in die Ablage übernommen werden muss
    case data(tempFile: URL, suggestedName: String)
}

/// Liest `NSItemProvider` aus (Drag & Drop) – in der festgelegten Reihenfolge.
nonisolated enum ShelfIngest {

    static func drafts(from providers: [NSItemProvider]) async -> [ShelfDraft] {
        var result: [ShelfDraft] = []
        for provider in providers {
            if let draft = await draft(from: provider) { result.append(draft) }
        }
        return result
    }

    static func draft(from provider: NSItemProvider) async -> ShelfDraft? {
        switch ShelfLogic.preference(for: provider.registeredTypeIdentifiers) {
        case .fileURL:
            guard let url = await loadURL(provider, type: .fileURL) else { return nil }
            return .file(url)
        case .url:
            guard let url = await loadURL(provider, type: .url) else { return nil }
            return url.isFileURL ? .file(url) : .link(url)
        case .text:
            guard let text = await loadText(provider), !text.isEmpty else { return nil }
            if let url = ShelfLogic.webURL(fromText: text) { return .link(url) }
            return .text(text)
        case .image(let type), .data(let type):
            guard let temp = await copyFileRepresentation(provider, type: type) else { return nil }
            let ext = type.preferredFilenameExtension ?? temp.pathExtension
            let base = provider.suggestedName.map(ShelfLogic.sanitizedFileName) ?? defaultName(for: type)
            let name = (base as NSString).pathExtension.isEmpty && !ext.isEmpty ? "\(base).\(ext)" : base
            return .data(tempFile: temp, suggestedName: name)
        case nil:
            return nil
        }
    }

    private static func defaultName(for type: UTType) -> String {
        let stamp = Date.now.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute().second())
            .replacingOccurrences(of: ":", with: ".")
            .replacingOccurrences(of: "/", with: "-")
        return type.conforms(to: .image) ? String(localized: "Bild \(stamp)") : String(localized: "Objekt \(stamp)")
    }

    private static func loadURL(_ provider: NSItemProvider, type: UTType) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                let url = data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                continuation.resume(returning: url)
            }
        }
    }

    private static func loadText(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier) { data, _ in
                if let data, let text = String(data: data, encoding: .utf8) {
                    continuation.resume(returning: text)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// Die Datei, die der Provider liefert, ist nur im Callback gültig – also sofort kopieren.
    private static func copyFileRepresentation(_ provider: NSItemProvider, type: UTType) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                guard let url else { return continuation.resume(returning: nil) }
                let target = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString, isDirectory: true)
                do {
                    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                    let copy = target.appendingPathComponent(url.lastPathComponent)
                    try FileManager.default.copyItem(at: url, to: copy)
                    continuation.resume(returning: copy)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
