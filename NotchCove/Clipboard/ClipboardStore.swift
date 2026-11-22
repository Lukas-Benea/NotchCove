import AppKit
import Observation
import SwiftData

/// Verlauf und Snippets der Zwischenablage (SwiftData), Bilder als PNG-Dateien.
@Observable
final class ClipboardStore {
    @ObservationIgnored let container: ModelContainer
    @ObservationIgnored private var context: ModelContext { container.mainContext }
    @ObservationIgnored let imagesDirectory: URL

    /// Gepinnte zuerst, dann neueste zuerst
    private(set) var entries: [ClipEntry] = []
    private(set) var snippets: [ClipSnippet] = []

    init(inMemory: Bool = false, baseDirectory: URL = AppInfo.supportDirectory) {
        imagesDirectory = baseDirectory.appendingPathComponent("Clipboard", isDirectory: true)
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        let configuration = inMemory
            ? ModelConfiguration(isStoredInMemoryOnly: true)
            : ModelConfiguration(url: baseDirectory.appendingPathComponent("Clipboard.store"))
        do {
            container = try ModelContainer(for: ClipEntry.self, ClipSnippet.self, configurations: configuration)
        } catch {
            container = try! ModelContainer(for: ClipEntry.self, ClipSnippet.self,
                                            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        reload()
    }

    func reload() {
        let all = (try? context.fetch(FetchDescriptor<ClipEntry>())) ?? []
        entries = all.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            if a.isPinned { return (a.pinnedAt ?? .distantPast) < (b.pinnedAt ?? .distantPast) }
            return a.lastUsedAt > b.lastUsedAt
        }
        snippets = (try? context.fetch(FetchDescriptor<ClipSnippet>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
    }

    func entry(withID id: UUID) -> ClipEntry? { entries.first { $0.id == id } }

    func imageURL(for entry: ClipEntry) -> URL? {
        entry.imageFileName.map { imagesDirectory.appendingPathComponent($0) }
    }

    /// Apps, aus denen schon kopiert wurde (für den Filter)
    var sourceApps: [(bundleID: String, name: String)] {
        var seen = Set<String>()
        return entries.compactMap { entry in
            guard let id = entry.sourceBundleID, seen.insert(id).inserted else { return nil }
            return (id, entry.sourceAppName ?? id)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Aufnehmen

    /// Neuer Eintrag oder – bei gleichem Inhalt – den vorhandenen nach oben schieben.
    @discardableResult
    func record(_ capture: ClipCapture, maxCount: Int, maxAge: TimeInterval?) -> ClipEntry? {
        let fingerprint = capture.fingerprint
        if let existing = entries.first(where: { $0.fingerprint == fingerprint }) {
            existing.lastUsedAt = .now
            if let app = capture.sourceBundleID {
                existing.sourceBundleID = app
                existing.sourceAppName = capture.sourceAppName
            }
            save()
            return existing
        }

        let entry = ClipEntry(kind: capture.kind, format: capture.format, text: capture.text, fingerprint: fingerprint)
        entry.rtfData = capture.rtfData
        entry.sourceBundleID = capture.sourceBundleID
        entry.sourceAppName = capture.sourceAppName
        if let png = capture.pngData {
            let name = "\(entry.id.uuidString).png"
            do {
                try png.write(to: imagesDirectory.appendingPathComponent(name))
                entry.imageFileName = name
            } catch {
                return nil
            }
        }
        context.insert(entry)
        save()
        trim(maxCount: maxCount, maxAge: maxAge)
        return entry
    }

    func trim(maxCount: Int, maxAge: TimeInterval?, now: Date = .now) {
        let infos = entries.map { ClipboardLogic.EntryInfo(id: $0.id, date: $0.lastUsedAt, isPinned: $0.isPinned) }
        let ids = ClipboardLogic.idsToTrim(infos, maxCount: maxCount, maxAge: maxAge, now: now)
        if !ids.isEmpty { delete(Set(ids)) }
    }

    // MARK: Ändern

    func touch(_ id: UUID) {
        guard let entry = entry(withID: id) else { return }
        entry.lastUsedAt = .now
        save()
    }

    func markPasted(_ id: UUID) {
        guard let entry = entry(withID: id) else { return }
        entry.pasteCount += 1
        entry.lastUsedAt = .now
        save()
    }

    func togglePin(_ ids: Set<UUID>) {
        let targets = entries.filter { ids.contains($0.id) }
        // Sind alle schon gepinnt → lösen, sonst alle pinnen
        let pin = !targets.allSatisfy(\.isPinned)
        for entry in targets {
            entry.isPinned = pin
            entry.pinnedAt = pin ? (entry.pinnedAt ?? .now) : nil
        }
        save()
    }

    func updateText(_ id: UUID, to text: String) {
        guard let entry = entry(withID: id), entry.kind == .text || entry.kind == .richText || entry.kind == .link else { return }
        entry.text = text
        entry.rtfData = nil
        entry.kindRaw = ClipKind.text.rawValue
        entry.formatRaw = ClipboardLogic.detectFormat(text).rawValue
        entry.fingerprint = ClipboardLogic.fingerprint(kind: .text, text: text)
        save()
    }

    func delete(_ ids: Set<UUID>) {
        for entry in entries where ids.contains(entry.id) {
            if let url = imageURL(for: entry) { try? FileManager.default.removeItem(at: url) }
            context.delete(entry)
        }
        save()
    }

    /// „Alles außer Gepinntem löschen“
    func deleteAllUnpinned() {
        delete(Set(entries.filter { !$0.isPinned }.map(\.id)))
    }

    // MARK: Snippets

    @discardableResult
    func addSnippet(title: String, body: String) -> ClipSnippet {
        let snippet = ClipSnippet(title: title, body: body, sortIndex: (snippets.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(snippet)
        save()
        return snippet
    }

    func updateSnippet(_ id: UUID, title: String, body: String) {
        guard let snippet = snippets.first(where: { $0.id == id }) else { return }
        snippet.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? String(localized: "Ohne Titel") : title
        snippet.body = body
        save()
    }

    func deleteSnippet(_ id: UUID) {
        guard let snippet = snippets.first(where: { $0.id == id }) else { return }
        context.delete(snippet)
        save()
    }

    private func save() {
        try? context.save()
        reload()
    }
}
