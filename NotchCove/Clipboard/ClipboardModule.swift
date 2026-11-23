import AppKit
import KeyboardShortcuts
import SwiftUI

extension KeyboardShortcuts.Name {
    static let openClipboard = Self("openClipboard", initial: .init(.v, modifiers: [.command, .shift]))
    static let toggleIsland = Self("toggleIsland")
    static let togglePrivateMode = Self("togglePrivateMode")
    static let pasteNextFromStack = Self("pasteNextFromStack")

    // Window Snap (⌃⌥⌘ + Pfeile)
    static let snapLeft = Self("snapLeft", initial: .init(.leftArrow, modifiers: [.control, .option, .command]))
    static let snapRight = Self("snapRight", initial: .init(.rightArrow, modifiers: [.control, .option, .command]))
    static let snapMaximize = Self("snapMaximize", initial: .init(.upArrow, modifiers: [.control, .option, .command]))
    static let snapCenter = Self("snapCenter", initial: .init(.downArrow, modifiers: [.control, .option, .command]))
    static let snapRestore = Self("snapRestore", initial: .init(.delete, modifiers: [.control, .option, .command]))
}

/// Ansichtszustand der Zwischenablage (Suche, Filter, Auswahl, Bearbeiten).
@Observable
final class ClipboardViewState {
    enum Mode: String { case history, snippets }
    enum Editing: Equatable {
        case entry(UUID)
        case snippet(UUID?)
    }

    var mode: Mode = .history
    var query = ""
    var kindFilter: ClipKind?
    var appFilter: String?
    var dateFilter: ClipboardLogic.DateFilter = .all
    var selected: Set<UUID> = []
    var cursor: UUID?
    var editing: Editing?
    var pasteStack = PasteStack()
    /// Erhöhen, um das Suchfeld zu fokussieren
    var focusSearchRequest = 0

    var hasFilter: Bool { kindFilter != nil || appFilter != nil || dateFilter != .all }
}

/// Modul „Zwischenablage“: Verlauf mit Passwort-Filter, Suche, Pinnen, Snippets.
final class ClipboardModule: NotchModule {
    static let moduleID = "clipboard"
    let id = ClipboardModule.moduleID
    let title = String(localized: "Zwischenablage")
    let icon = "clipboard"

    let store: ClipboardStore
    let paste: PasteService
    let settings: AppSettings
    let shelf: ShelfStore
    let state = ClipboardViewState()
    var usesHorizontalScrolling: Bool { true }
    private let monitor = ClipboardMonitor()
    private let screenshots = ScreenshotWatcher()
    private var isActive = false

    init(store: ClipboardStore, paste: PasteService, settings: AppSettings, shelf: ShelfStore) {
        self.store = store
        self.paste = paste
        self.settings = settings
        self.shelf = shelf

        monitor.isPaused = { [settings] in settings.clipboardPaused }
        monitor.excludedApps = { [settings] in Set(settings.clipboardExcludedApps) }
        monitor.onCapture = { [weak self] capture in self?.record(capture) }
        screenshots.onScreenshot = { [weak self] url in self?.importScreenshot(url) }

        observe({ [settings] in _ = settings.importScreenshots },
                onChange: { [weak self] in self?.updateScreenshotWatcher() })
        observe({ [settings] in _ = (settings.clipboardMaxEntries, settings.clipboardMaxAge) },
                onChange: { [weak self] in self?.trim() })
    }

    // MARK: Lebenszyklus (Monitore nur, wenn aktiv)

    func activate() {
        guard !AppInfo.isRunningTests else { return }
        isActive = true
        monitor.start()
        updateScreenshotWatcher()
        trim()
    }

    func deactivate() {
        isActive = false
        monitor.stop()
        screenshots.stop()
    }

    private func updateScreenshotWatcher() {
        isActive && settings.importScreenshots ? screenshots.start() : screenshots.stop()
    }

    private func trim() {
        store.trim(maxCount: settings.clipboardMaxEntries, maxAge: settings.clipboardMaxAge.interval)
    }

    private func record(_ capture: ClipCapture) {
        guard let entry = store.record(capture, maxCount: settings.clipboardMaxEntries,
                                       maxAge: settings.clipboardMaxAge.interval) else { return }
        if settings.pasteStackEnabled { state.pasteStack.push(entry.id) }
    }

    private func importScreenshot(_ url: URL) {
        shelf.add([.file(url)])
        guard settings.clipboardPaused == false,
              let data = try? Data(contentsOf: url), data.count <= ClipboardMonitor.maxImageBytes else { return }
        let png = url.pathExtension.lowercased() == "png"
            ? data
            : NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
        guard let png else { return }
        record(ClipCapture(kind: .image, pngData: png, sourceBundleID: "com.apple.screencaptureui",
                           sourceAppName: String(localized: "Bildschirmfoto")))
    }

    // MARK: Gefilterte Einträge

    var visibleEntries: [ClipEntry] {
        let now = Date.now
        return store.entries.filter { entry in
            if let kind = state.kindFilter, entry.kind != kind { return false }
            if let app = state.appFilter, entry.sourceBundleID != app { return false }
            if !state.dateFilter.includes(entry.lastUsedAt, now: now) { return false }
            guard !state.query.isEmpty else { return true }
            let haystack = [entry.text, entry.sourceAppName, entry.kind.title].compactMap { $0 }.joined(separator: " ")
            return ClipboardLogic.matches(haystack, query: state.query)
        }
    }

    var visibleSnippets: [ClipSnippet] {
        guard !state.query.isEmpty else { return store.snippets }
        return store.snippets.filter { ClipboardLogic.matches("\($0.title) \($0.body)", query: state.query) }
    }

    /// Ziel für Aktionen: Auswahl, wenn der Eintrag dazugehört – sonst nur der Eintrag
    func targets(for id: UUID) -> [UUID] {
        guard state.selected.contains(id) else { return [id] }
        return visibleEntries.map(\.id).filter(state.selected.contains)
    }

    // MARK: Aktionen

    func activateEntry(_ id: UUID, flags: NSEvent.ModifierFlags) {
        let plain = flags.contains(.option)
        if flags.contains(.shift) {
            if state.selected.contains(id) { state.selected.remove(id) } else { state.selected.insert(id) }
            state.cursor = id
            return
        }
        state.cursor = id
        state.selected = [id]
        if flags.contains(.command) { paste.paste(id, plain: plain) } else { paste.copy(id, plain: plain) }
    }

    func snippetText(_ snippet: ClipSnippet) -> String {
        let clipboard = NSPasteboard.general.string(forType: .string) ?? ""
        return ClipboardLogic.fillTemplate(snippet.body, clipboard: clipboard)
    }

    func useSnippet(_ snippet: ClipSnippet, paste shouldPaste: Bool) {
        let text = snippetText(snippet)
        shouldPaste ? paste.paste(text: text) : paste.copy(text: text, message: String(localized: "„\(snippet.title)“ kopiert"))
    }

    func copyCombined(_ ids: [UUID], headings: Bool) {
        let entries = ids.compactMap(store.entry(withID:)).filter { $0.text != nil && $0.kind != .image }
        guard !entries.isEmpty else { return }
        let parts = entries.enumerated().map { index, entry in
            (title: entry.sourceAppName.map { "\($0) – \(index + 1)" } ?? String(localized: "Eintrag \(index + 1)"), text: entry.text ?? "")
        }
        let text = ClipboardLogic.combine(parts, style: headings ? .markdownHeadings : .separator("\n\n"))
        paste.copy(text: text, message: String(localized: "\(entries.count) Einträge als Block kopiert"))
    }

    func copyAsCodeBlock(_ id: UUID) {
        guard let text = store.entry(withID: id)?.text else { return }
        paste.copy(text: ClipboardLogic.codeBlock(text), message: String(localized: "Als Codeblock kopiert"))
    }

    func addToShelf(_ ids: [UUID]) {
        var drafts: [ShelfDraft] = []
        for entry in ids.compactMap(store.entry(withID:)) {
            switch entry.kind {
            case .files: drafts += entry.filePaths.map { .file(URL(fileURLWithPath: $0)) }
            case .link: if let url = entry.text.flatMap(URL.init(string:)) { drafts.append(.link(url)) }
            case .text, .richText, .color: if let text = entry.text { drafts.append(.text(text)) }
            case .image:
                guard let source = store.imageURL(for: entry) else { continue }
                let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
                let copy = temp.appendingPathComponent("Bild.png")
                if (try? FileManager.default.copyItem(at: source, to: copy)) != nil {
                    drafts.append(.data(tempFile: copy, suggestedName: String(localized: "Bild aus Zwischenablage.png")))
                }
            }
        }
        shelf.add(drafts)
        paste.report(IslandMessage(text: String(localized: "In die Ablage gelegt"), symbol: "tray.and.arrow.down"))
    }

    func saveAsSnippet(_ id: UUID) {
        guard let entry = store.entry(withID: id), let text = entry.text else { return }
        let snippet = store.addSnippet(title: ShelfLogic.title(forText: text, limit: 30), body: text)
        state.mode = .snippets
        state.editing = .snippet(snippet.id)
    }

    /// Lokale KI (Apple Intelligence): Ergebnis kommt in die Zwischenablage und damit in den Verlauf.
    func runAI(_ action: LocalAI.Action, on id: UUID) {
        guard let text = store.entry(withID: id)?.text, !text.isEmpty else { return }
        paste.report(IslandMessage(text: "\(action.title) …", symbol: "apple.intelligence"))
        Task {
            do {
                let result = try await LocalAI.run(action, on: text)
                paste.copy(text: result, message: String(localized: "\(action.title): Ergebnis kopiert"))
            } catch {
                paste.report(IslandMessage(text: error.localizedDescription))
            }
        }
    }

    func pasteNextFromStack() {
        guard let id = state.pasteStack.popFirst() else {
            return paste.report(IslandMessage(text: String(localized: "Der Stapel ist leer"), symbol: "square.stack"))
        }
        paste.paste(id)
    }

    func pasteboardWriters(for ids: [UUID]) -> [NSPasteboardWriting] {
        ids.compactMap(store.entry(withID:)).flatMap { entry -> [NSPasteboardWriting] in
            switch entry.kind {
            case .files: entry.filePaths.map { URL(fileURLWithPath: $0) as NSURL }
            case .image: store.imageURL(for: entry).map { [$0 as NSURL] } ?? []
            case .link: entry.text.flatMap(URL.init(string:)).map { [$0 as NSURL] } ?? []
            case .text, .richText, .color: entry.text.map { [$0 as NSString] } ?? []
            }
        }
    }

    // MARK: Ansicht

    func expandedView(island: NotchViewModel?) -> AnyView {
        AnyView(ClipboardView(module: self, island: island))
    }

    // MARK: Tastatur

    func handleKey(_ event: NSEvent, island: NotchViewModel) -> Bool {
        guard state.editing == nil else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let command = flags.contains(.command)
        let ids = state.mode == .history ? visibleEntries.map(\.id) : visibleSnippets.map(\.id)

        // ⌘1–⌘9: Eintrag 1–9 direkt einfügen
        if command, !flags.contains(.shift), let digit = Int(event.charactersIgnoringModifiers ?? ""), (1...9).contains(digit) {
            guard digit <= ids.count else { return true }
            let id = ids[digit - 1]
            if state.mode == .history {
                paste.paste(id, plain: flags.contains(.option))
            } else if let snippet = store.snippets.first(where: { $0.id == id }) {
                useSnippet(snippet, paste: true)
            }
            return true
        }

        switch event.keyCode {
        case 123, 124: // ← →
            guard state.query.isEmpty || flags.contains(.option), !ids.isEmpty else { return false }
            let index = state.cursor.flatMap(ids.firstIndex(of:)) ?? -1
            let next = event.keyCode == 124 ? min(index + 1, ids.count - 1) : max(index - 1, 0)
            state.cursor = ids[next]
            state.selected = [ids[next]]
            return true
        case 36, 76: // Return
            guard let cursor = state.cursor ?? ids.first else { return false }
            if state.mode == .history {
                command ? paste.copy(cursor, plain: flags.contains(.option))
                        : paste.paste(cursor, plain: flags.contains(.option))
            } else if let snippet = store.snippets.first(where: { $0.id == cursor }) {
                useSnippet(snippet, paste: !command)
            }
            return true
        case 35 where command && flags.contains(.shift): // ⇧⌘P
            guard state.mode == .history, let cursor = state.cursor else { return true }
            store.togglePin(Set(targets(for: cursor)))
            return true
        case 51 where command: // ⌘⌫
            guard state.mode == .history, let cursor = state.cursor else { return true }
            store.delete(Set(targets(for: cursor)))
            state.selected.removeAll()
            state.cursor = nil
            return true
        case 8 where command && state.query.isEmpty: // ⌘C
            guard let cursor = state.cursor else { return false }
            let targets = targets(for: cursor)
            targets.count > 1 ? copyCombined(targets, headings: false) : paste.copy(cursor)
            return true
        case 53 where !state.query.isEmpty: // Escape leert zuerst die Suche
            state.query = ""
            return true
        default:
            return false
        }
    }
}
