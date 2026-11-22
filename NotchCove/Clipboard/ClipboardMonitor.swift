import AppKit

/// Beobachtet die Zwischenablage. `NSPasteboard` meldet keine Änderungen,
/// daher wird der `changeCount` alle 0,5 s abgefragt – nur solange das Modul aktiv ist.
final class ClipboardMonitor {
    var onCapture: (ClipCapture) -> Void = { _ in }
    var isPaused: () -> Bool = { false }
    var excludedApps: () -> Set<String> = { [] }

    private let pasteboard = NSPasteboard.general
    private var lastChangeCount: Int
    private var timer: Timer?

    /// Größere Inhalte werden nicht gespeichert
    static let maxTextLength = 1_000_000
    static let maxImageBytes = 25 * 1024 * 1024
    static let maxRTFBytes = 2 * 1024 * 1024

    init() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    var isRunning: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        lastChangeCount = pasteboard.changeCount
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func check() {
        let count = pasteboard.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count

        let types = pasteboard.types?.map(\.rawValue) ?? []
        let source = NSWorkspace.shared.frontmostApplication
        if ClipboardLogic.skipReason(types: types, sourceBundleID: source?.bundleIdentifier,
                                     excludedApps: excludedApps(), isPaused: isPaused()) != nil {
            return
        }
        guard var capture = Self.read(pasteboard) else { return }
        capture.sourceBundleID = source?.bundleIdentifier
        capture.sourceAppName = source?.localizedName
        onCapture(capture)
    }

    /// Liest den wichtigsten Inhalt: Dateien → Bild → Farbe → (formatierter) Text.
    static func read(_ pasteboard: NSPasteboard) -> ClipCapture? {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            let paths = urls.map { url -> String in
                let path = url.path(percentEncoded: false)
                // Ordner und Bundles enden auf „/“ – für Anzeige und Duplikate entfernen
                return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
            }
            return ClipCapture(kind: .files, text: paths.joined(separator: "\n"))
        }

        let string = pasteboard.string(forType: .string)

        // Bild nur, wenn kein Text dabei ist (z. B. Bild aus dem Browser kopiert) oder es ein reines Bild ist
        if string == nil || string?.isEmpty == true,
           let png = pngData(from: pasteboard), png.count <= maxImageBytes {
            return ClipCapture(kind: .image, pngData: png)
        }

        if string == nil, let color = NSColor(from: pasteboard)?.usingColorSpace(.sRGB) {
            let rgba = RGBAColor(red: color.redComponent, green: color.greenComponent,
                                 blue: color.blueComponent, alpha: color.alphaComponent)
            return ClipCapture(kind: .color, text: rgba.hex)
        }

        guard let string, !string.isEmpty, string.count <= maxTextLength else { return nil }
        let format = ClipboardLogic.detectFormat(string)
        if format == .url {
            return ClipCapture(kind: .link, text: string.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if format == .color {
            return ClipCapture(kind: .color, text: string.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let rtf = pasteboard.data(forType: .rtf), rtf.count <= maxRTFBytes {
            return ClipCapture(kind: .richText, text: string, rtfData: rtf)
        }
        return ClipCapture(kind: .text, text: string)
    }

    private static func pngData(from pasteboard: NSPasteboard) -> Data? {
        if let png = pasteboard.data(forType: .png) { return png }
        if let tiff = pasteboard.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff) {
            return rep.representation(using: .png, properties: [:])
        }
        return nil
    }
}

/// Merkt sich die zuletzt aktive fremde App – dorthin wird eingefügt.
final class FrontmostAppTracker {
    private(set) var lastApp: NSRunningApplication?
    private var observer: NSObjectProtocol?

    func start() {
        lastApp = Self.foreign(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let app = Self.foreign(app) { self?.lastApp = app }
            }
        }
    }

    private static func foreign(_ app: NSRunningApplication?) -> NSRunningApplication? {
        guard let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        return app
    }
}
