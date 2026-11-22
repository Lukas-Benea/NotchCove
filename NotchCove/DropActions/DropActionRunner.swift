import AppKit
import Observation
import UniformTypeIdentifiers

/// Eine Datei, auf die eine Aktion angewendet wird.
struct ActionInput: Equatable {
    var url: URL
    /// Temporäre Datei aus einem Drag ohne eigenen Ort (z. B. Bild aus dem Browser)
    var isTemporary: Bool

    var descriptor: DropActionLogic.Input {
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey, .isVolumeKey])
        return DropActionLogic.Input(type: values?.contentType ?? UTType(filenameExtension: url.pathExtension) ?? .data,
                                     isVolume: values?.isVolume ?? false,
                                     isDirectory: values?.isDirectory ?? false)
    }

    static func from(_ drafts: [ShelfDraft]) -> [ActionInput] {
        drafts.compactMap { draft in
            switch draft {
            case .file(let url): ActionInput(url: url, isTemporary: false)
            case .data(let url, let name):
                // Temporäre Datei sinnvoll benennen
                ActionInput(url: Self.rename(url, to: name), isTemporary: true)
            case .link, .text: nil
            }
        }
    }

    private static func rename(_ url: URL, to name: String) -> URL {
        let target = url.deletingLastPathComponent().appendingPathComponent(ShelfLogic.sanitizedFileName(name))
        guard target != url, (try? FileManager.default.moveItem(at: url, to: target)) != nil else { return url }
        return target
    }
}

/// Auf die Auswahl wartende Eingaben (Variante A: Feld „Aktionen“).
struct PendingActions: Equatable {
    var inputs: [ActionInput]
    var applicable: [DropAction]
}

/// Führt Drop-Aktionen aus, legt Ergebnisse ab und meldet sich in der Insel.
@Observable
final class DropActionRunner {
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let shelf: ShelfStore
    @ObservationIgnored var report: (IslandMessage) -> Void = { _ in }
    private(set) var running: Set<DropAction> = []

    init(settings: AppSettings, shelf: ShelfStore) {
        self.settings = settings
        self.shelf = shelf
    }

    /// Passende und eingeschaltete Aktionen, in der eingestellten Reihenfolge.
    func applicableActions(for inputs: [ActionInput]) -> [DropAction] {
        let possible = Set(DropActionLogic.applicable(for: inputs.map(\.descriptor)))
        return settings.enabledDropActions.filter(possible.contains)
    }

    // MARK: Ausführen

    func run(_ action: DropAction, on inputs: [ActionInput], anchor: NSView? = nil) async {
        guard !inputs.isEmpty, !running.contains(action) else { return }
        guard DropActionLogic.applicable(for: inputs.map(\.descriptor)).contains(action) else {
            return report(IslandMessage(text: String(localized: "„\(action.title)“ passt nicht zu diesem Inhalt")))
        }
        let urls = inputs.map(\.url)

        switch action {
        case .copyToFolder, .moveToFolder:
            return presentFolderMenu(for: action, urls: urls, anchor: anchor)
        case .openWith:
            return presentOpenWithMenu(for: urls[0], anchor: anchor)
        case .moveToTrash:
            return trash(urls)
        case .eject:
            return eject(urls)
        default:
            break
        }

        running.insert(action)
        defer { running.remove(action) }
        do {
            switch action {
            case .recognizeText:
                let text = try await Task.detached(priority: .userInitiated) { try DropActionEngine.recognizeText(urls) }.value
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                report(IslandMessage(text: String(localized: "Text erkannt und kopiert (\(text.count.formatted()) Zeichen)"), symbol: "text.viewfinder"))
            case .saveToICloud:
                guard let directory = DropActionEngine.iCloudDriveDirectory else { throw DropActionEngine.Failure.iCloudUnavailable }
                let results = try await Task.detached { try DropActionEngine.copy(urls, to: directory) }.value
                report(IslandMessage(text: results.count == 1 ? String(localized: "In iCloud Drive gesichert") : String(localized: "\(results.count) Dateien in iCloud Drive"),
                                     symbol: "icloud.and.arrow.up"))
            case .imagesToPDF, .zip:
                let directory = outputDirectory(for: inputs[0])
                let result = try await Task.detached(priority: .userInitiated) {
                    action == .zip ? try DropActionEngine.zip(urls, into: directory.url)
                                   : try DropActionEngine.imagesToPDF(urls, into: directory.url)
                }.value
                deliver([result], staged: directory.isStaging)
            default:
                var results: [URL] = []
                var staged = false
                for input in inputs {
                    let directory = outputDirectory(for: input)
                    staged = staged || directory.isStaging
                    let quality = settings.jpegQuality
                    let maxEdge = CGFloat(settings.resizeMaxEdge)
                    let url = input.url
                    let result = try await Task.detached(priority: .userInitiated) {
                        try Self.perform(action, on: url, into: directory.url, quality: quality, maxEdge: maxEdge)
                    }.value
                    results.append(result)
                }
                deliver(results, staged: staged)
            }
        } catch {
            report(IslandMessage(text: error.localizedDescription))
        }
    }

    nonisolated private static func perform(_ action: DropAction, on url: URL, into directory: URL,
                                            quality: Double, maxEdge: CGFloat) throws -> URL {
        switch action {
        case .toJPEG, .toPNG, .toHEIC, .toWebP, .toTIFF:
            try DropActionEngine.convert(url, to: action.targetType!, quality: quality, into: directory)
        case .resize:
            try DropActionEngine.resize(url, maxEdge: maxEdge, quality: quality, into: directory)
        case .removeBackground:
            try DropActionEngine.removeBackground(url, into: directory)
        case .unzip:
            try DropActionEngine.unzip(url, into: directory)
        default:
            throw DropActionEngine.Failure.processFailed(String(localized: "Nicht unterstützt"))
        }
    }

    // MARK: Ziel & Ablage

    private struct OutputDirectory: Sendable {
        var url: URL
        var isStaging: Bool
    }

    /// Neben das Original – außer bei „Nur Ablage“, temporären Eingaben oder schreibgeschützten Ordnern.
    private func outputDirectory(for input: ActionInput) -> OutputDirectory {
        let parent = input.url.deletingLastPathComponent()
        if settings.dropResultLocation != .shelfOnly, !input.isTemporary,
           FileManager.default.isWritableFile(atPath: parent.path(percentEncoded: false)) {
            return OutputDirectory(url: parent, isStaging: false)
        }
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        return OutputDirectory(url: staging, isStaging: true)
    }

    private func deliver(_ results: [URL], staged: Bool) {
        if staged {
            shelf.add(results.map { .data(tempFile: $0, suggestedName: $0.lastPathComponent) })
        } else if settings.dropResultLocation == .besideOriginalAndShelf {
            shelf.add(results.map { .file($0) })
        }
        let text = results.count == 1 ? String(localized: "„\(results[0].lastPathComponent)“ erstellt") : String(localized: "\(results.count) Dateien erstellt")
        report(IslandMessage(text: text, symbol: "checkmark.circle"))
    }

    // MARK: Aktionen mit Menü oder ohne Ergebnisdatei

    private func trash(_ urls: [URL]) {
        NSWorkspace.shared.recycle(urls) { [weak self] moved, error in
            let count = moved.count
            let failed = error != nil
            Task { @MainActor in
                self?.report(failed
                    ? IslandMessage(text: String(localized: "Konnte nicht in den Papierkorb legen"))
                    : IslandMessage(text: count == 1 ? String(localized: "In den Papierkorb gelegt") : String(localized: "\(count) Objekte im Papierkorb"), symbol: "trash"))
            }
        }
    }

    private func eject(_ urls: [URL]) {
        for url in urls {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                report(IslandMessage(text: String(localized: "„\(url.lastPathComponent)“ ausgeworfen"), symbol: "eject"))
            } catch {
                report(IslandMessage(text: String(localized: "„\(url.lastPathComponent)“ wird noch benutzt")))
            }
        }
    }

    private func presentFolderMenu(for action: DropAction, urls: [URL], anchor: NSView?) {
        let move = action == .moveToFolder
        let menu = NSMenu()
        for path in settings.favoriteFolders {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            let item = ClosureMenuItem(FileManager.default.displayName(atPath: path)) { [weak self] in
                self?.transfer(urls, to: folder, move: move)
            }
            let icon = NSWorkspace.shared.icon(forFile: path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
        }
        if !settings.favoriteFolders.isEmpty { menu.addItem(.separator()) }
        menu.addItem(ClosureMenuItem(String(localized: "Ordner wählen …"), symbol: "folder.badge.questionmark") { [weak self] in
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.prompt = move ? String(localized: "Hierher verschieben") : String(localized: "Hierher kopieren")
            NSApp.activate()
            guard panel.runModal() == .OK, let folder = panel.url else { return }
            self?.transfer(urls, to: folder, move: move)
        })
        popUp(menu, anchor: anchor)
    }

    private func transfer(_ urls: [URL], to folder: URL, move: Bool) {
        do {
            let results = move ? try DropActionEngine.move(urls, to: folder) : try DropActionEngine.copy(urls, to: folder)
            let folderName = folder.lastPathComponent
            report(IslandMessage(text: move ? String(localized: "\(results.count) verschoben nach „\(folderName)“") : String(localized: "\(results.count) kopiert nach „\(folderName)“"),
                                 symbol: "checkmark.circle"))
        } catch {
            report(IslandMessage(text: error.localizedDescription))
        }
    }

    private func presentOpenWithMenu(for url: URL, anchor: NSView?) {
        let menu = NSMenu()
        for app in NSWorkspace.shared.urlsForApplications(toOpen: url).prefix(14) {
            let item = ClosureMenuItem(FileManager.default.displayName(atPath: app.path(percentEncoded: false))) {
                NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            }
            let icon = NSWorkspace.shared.icon(forFile: app.path(percentEncoded: false))
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
        }
        popUp(menu, anchor: anchor)
    }

    private func popUp(_ menu: NSMenu, anchor: NSView?) {
        guard let anchor else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.isFlipped ? anchor.bounds.maxY : 0), in: anchor)
    }
}
