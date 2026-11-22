import AppKit
import ApplicationServices

/// Bedienungshilfen-Recht: nötig für direktes Einfügen (⌘V senden) und Window Snap.
enum AccessibilityPermission {
    static var isGranted: Bool { AXIsProcessTrusted() }

    /// Zeigt die Systemabfrage (nur beim ersten Mal) und öffnet sonst die Einstellungen.
    static func request() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) { openSettings() }
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Legt Verlaufseinträge in die Zwischenablage und fügt sie auf Wunsch direkt ein.
final class PasteService {
    private let store: ClipboardStore
    private let tracker: FrontmostAppTracker
    var report: (IslandMessage) -> Void = { _ in }
    /// Insel schließen, bevor eingefügt wird
    var closeIsland: () -> Void = {}

    init(store: ClipboardStore, tracker: FrontmostAppTracker) {
        self.store = store
        self.tracker = tracker
    }

    // MARK: Kopieren

    func copy(_ id: UUID, plain: Bool = false, silent: Bool = false) {
        guard let entry = store.entry(withID: id) else { return }
        write(entry, plain: plain)
        store.touch(id)
        if !silent { report(IslandMessage(text: plain ? String(localized: "Als reiner Text kopiert") : String(localized: "Kopiert"), symbol: "checkmark.circle")) }
    }

    /// Beliebigen Text kopieren (Codeblock, Snippet, zusammengefasste Einträge)
    func copy(text: String, message: String = String(localized: "Kopiert")) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        // Neuer Inhalt: soll im Verlauf landen, daher ohne interne Markierung
        report(IslandMessage(text: message, symbol: "checkmark.circle"))
    }

    func write(_ entry: ClipEntry, plain: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        switch entry.kind {
        case .text, .link, .color:
            pasteboard.setString(entry.text ?? "", forType: .string)
            if entry.kind == .link, let url = entry.text.flatMap(URL.init(string:)) {
                pasteboard.setString(url.absoluteString, forType: .URL)
            }
        case .richText:
            if !plain, let rtf = entry.rtfData { pasteboard.setData(rtf, forType: .rtf) }
            pasteboard.setString(entry.text ?? "", forType: .string)
        case .image:
            if let url = store.imageURL(for: entry), let data = try? Data(contentsOf: url) {
                pasteboard.setData(data, forType: .png)
                if let image = NSImage(data: data), let tiff = image.tiffRepresentation {
                    pasteboard.setData(tiff, forType: .tiff)
                }
            }
        case .files:
            let urls = entry.filePaths.map { URL(fileURLWithPath: $0) as NSURL }
            pasteboard.writeObjects(urls)
        }
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType(ClipboardLogic.internalType))
    }

    // MARK: Direkt einfügen

    /// Kopiert den Eintrag, holt die vorherige App nach vorne und sendet ⌘V.
    func paste(_ id: UUID, plain: Bool = false) {
        guard let entry = store.entry(withID: id) else { return }
        write(entry, plain: plain)
        store.markPasted(id)
        pasteCurrentClipboard()
    }

    func paste(text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        pasteCurrentClipboard()
    }

    private func pasteCurrentClipboard() {
        guard AccessibilityPermission.isGranted else {
            report(IslandMessage(text: String(localized: "Kopiert – zum direkten Einfügen Bedienungshilfen erlauben"), symbol: "hand.raised"))
            return
        }
        closeIsland()
        tracker.lastApp?.activate()
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            Self.sendCommandV()
        }
    }

    private static func sendCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9
        let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cgAnnotatedSessionEventTap)
        up?.post(tap: .cgAnnotatedSessionEventTap)
    }
}
