import AppKit
import Observation
import SwiftData

/// Speichert die Ablage (SwiftData) und verwaltet abgelegte Dateien.
@Observable
final class ShelfStore {
    @ObservationIgnored let container: ModelContainer
    @ObservationIgnored private var context: ModelContext { container.mainContext }
    /// Hier landen Daten ohne eigene Datei (Bilder aus dem Browser usw.)
    @ObservationIgnored let filesDirectory: URL

    private(set) var tabs: [ShelfTab] = []
    private(set) var items: [ShelfItem] = []
    var selectedTabID: UUID?
    /// Zuletzt hinzugefügte Einträge – für die kleine Hüpf-Animation
    private(set) var recentlyAddedIDs: Set<UUID> = []

    init(inMemory: Bool = false, baseDirectory: URL = AppInfo.supportDirectory) {
        filesDirectory = baseDirectory.appendingPathComponent("Shelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: filesDirectory, withIntermediateDirectories: true)

        let configuration = inMemory
            ? ModelConfiguration(isStoredInMemoryOnly: true)
            : ModelConfiguration(url: baseDirectory.appendingPathComponent("Shelf.store"))
        do {
            container = try ModelContainer(for: ShelfItem.self, ShelfTab.self, configurations: configuration)
        } catch {
            // Beschädigte Datenbank: lieber leer starten als abstürzen
            container = try! ModelContainer(for: ShelfItem.self, ShelfTab.self,
                                            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        reload()
        if tabs.isEmpty { addTab(name: String(localized: "Allgemein")) }
        if selectedTabID == nil || !tabs.contains(where: { $0.id == selectedTabID }) {
            selectedTabID = tabs.first?.id
        }
    }

    // MARK: Lesen

    func reload() {
        tabs = (try? context.fetch(FetchDescriptor<ShelfTab>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
        items = (try? context.fetch(FetchDescriptor<ShelfItem>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
    }

    var currentTabID: UUID? { selectedTabID ?? tabs.first?.id }

    func items(inTab tabID: UUID?) -> [ShelfItem] {
        let fallback = tabs.first?.id
        return items.filter { ($0.tabID ?? fallback) == tabID }
    }

    func item(withID id: UUID) -> ShelfItem? {
        items.first { $0.id == id }
    }

    /// Dateipfad eines Eintrags (Bookmark auflösen). `nil`, wenn die Datei fehlt.
    func fileURL(for item: ShelfItem) -> URL? {
        switch item.kind {
        case .file:
            guard let bookmark = item.bookmark else { return nil }
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI],
                                     relativeTo: nil, bookmarkDataIsStale: &isStale),
                  FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
            else { return nil }
            if isStale, let fresh = try? url.bookmarkData() {
                item.bookmark = fresh
                save()
            }
            return url
        case .ownedFile:
            guard let name = item.storedFileName else { return nil }
            let url = filesDirectory.appendingPathComponent(name)
            return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
        case .link, .text:
            return nil
        }
    }

    func webURL(for item: ShelfItem) -> URL? {
        item.kind == .link ? item.urlString.flatMap(URL.init(string:)) : nil
    }

    // MARK: Hinzufügen

    @discardableResult
    func add(providers: [NSItemProvider]) async -> [ShelfItem] {
        let drafts = await ShelfIngest.drafts(from: providers)
        return add(drafts)
    }

    @discardableResult
    func add(_ drafts: [ShelfDraft], toTab tabID: UUID? = nil) -> [ShelfItem] {
        let tab = tabID ?? currentTabID
        var front = (items(inTab: tab).map(\.sortIndex).min() ?? 0)
        var added: [ShelfItem] = []

        // Umgekehrt einfügen, damit die Reihenfolge des Drags erhalten bleibt
        for draft in drafts.reversed() {
            if let existing = duplicate(of: draft, inTab: tab) {
                front -= 1
                existing.sortIndex = front
                added.append(existing)
                continue
            }
            guard let item = makeItem(from: draft, tab: tab) else { continue }
            front -= 1
            item.sortIndex = front
            context.insert(item)
            added.append(item)
        }
        save()
        flagRecentlyAdded(Set(added.map(\.id)))
        return added
    }

    private func makeItem(from draft: ShelfDraft, tab: UUID?) -> ShelfItem? {
        switch draft {
        case .file(let url):
            guard let bookmark = try? url.bookmarkData() else { return nil }
            let item = ShelfItem(kind: .file, title: url.lastPathComponent, tabID: tab, sortIndex: 0)
            item.bookmark = bookmark
            return item
        case .link(let url):
            let item = ShelfItem(kind: .link, title: ShelfLogic.title(forLink: url), tabID: tab, sortIndex: 0)
            item.urlString = url.absoluteString
            return item
        case .text(let text):
            let item = ShelfItem(kind: .text, title: ShelfLogic.title(forText: text), tabID: tab, sortIndex: 0)
            item.text = text
            return item
        case .data(let tempFile, let suggestedName):
            let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: filesDirectory.path(percentEncoded: false))) ?? [])
            let name = ShelfLogic.uniqueFileName(ShelfLogic.sanitizedFileName(suggestedName), existing: existing)
            let target = filesDirectory.appendingPathComponent(name)
            do {
                try FileManager.default.moveItem(at: tempFile, to: target)
            } catch {
                return nil
            }
            let item = ShelfItem(kind: .ownedFile, title: name, tabID: tab, sortIndex: 0)
            item.storedFileName = name
            return item
        }
    }

    /// Gleiche Datei / gleicher Link / gleicher Text im selben Tab → nach vorne holen statt doppelt anlegen.
    private func duplicate(of draft: ShelfDraft, inTab tab: UUID?) -> ShelfItem? {
        let candidates = items(inTab: tab)
        switch draft {
        case .file(let url):
            let path = url.standardizedFileURL.path(percentEncoded: false)
            return candidates.first { $0.kind == .file && fileURL(for: $0)?.standardizedFileURL.path(percentEncoded: false) == path }
        case .link(let url):
            return candidates.first { $0.kind == .link && $0.urlString == url.absoluteString }
        case .text(let text):
            return candidates.first { $0.kind == .text && $0.text == text }
        case .data:
            return nil
        }
    }

    private func flagRecentlyAdded(_ ids: Set<UUID>) {
        recentlyAddedIDs = ids
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            self?.recentlyAddedIDs.subtract(ids)
        }
    }

    // MARK: Ändern

    func remove(_ ids: Set<UUID>) {
        for item in items where ids.contains(item.id) {
            if item.kind == .ownedFile, let url = fileURL(for: item) {
                try? FileManager.default.removeItem(at: url)
            }
            context.delete(item)
        }
        save()
    }

    func removeAll(inTab tabID: UUID?) {
        remove(Set(items(inTab: tabID).map(\.id)))
    }

    func rename(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let item = item(withID: id) else { return }
        item.title = trimmed
        save()
    }

    func move(_ ids: Set<UUID>, toTab tabID: UUID) {
        var front = (items(inTab: tabID).map(\.sortIndex).min() ?? 0)
        for item in items where ids.contains(item.id) {
            front -= 1
            item.tabID = tabID
            item.sortIndex = front
        }
        save()
    }

    /// Entfernt Einträge nach der Aufräum-Regel und solche, deren Datei verschwunden ist,
    /// wenn sie NotchCove selbst gehört hat.
    func cleanUp(policy: ShelfCleanupPolicy, now: Date = .now) {
        let expired = ShelfLogic.expiredIDs(items.map { ($0.id, $0.createdAt) }, policy: policy, now: now)
        let orphaned = items.filter { $0.kind == .ownedFile && fileURL(for: $0) == nil }.map(\.id)
        let ids = Set(expired + orphaned)
        if !ids.isEmpty { remove(ids) }
    }

    // MARK: Tabs

    @discardableResult
    func addTab(name: String) -> ShelfTab {
        let tab = ShelfTab(name: name, sortIndex: (tabs.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(tab)
        save()
        return tab
    }

    func renameTab(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let tab = tabs.first(where: { $0.id == id }) else { return }
        tab.name = trimmed
        save()
    }

    /// Der letzte Tab bleibt immer bestehen. Einträge wandern in den ersten verbleibenden Tab.
    func deleteTab(_ id: UUID) {
        guard tabs.count > 1, let tab = tabs.first(where: { $0.id == id }),
              let target = tabs.first(where: { $0.id != id })
        else { return }
        let orphans = Set(items(inTab: id).map(\.id))
        context.delete(tab)
        save()
        move(orphans, toTab: target.id)
        if selectedTabID == id { selectedTabID = target.id }
    }

    private func save() {
        try? context.save()
        reload()
    }
}
