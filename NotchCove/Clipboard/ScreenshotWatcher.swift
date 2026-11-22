import Foundation

/// Beobachtet den Screenshot-Ordner (FSEvents über `DispatchSource`) und meldet neue Bildschirmfotos.
final class ScreenshotWatcher {
    var onScreenshot: (URL) -> Void = { _ in }

    private var source: DispatchSourceFileSystemObject?
    private var seen = Set<String>()
    private(set) var directory: URL?

    /// Ordner aus `defaults read com.apple.screencapture location`, sonst Schreibtisch.
    static var screenshotDirectory: URL {
        if let path = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !path.isEmpty {
            let expanded = (path as NSString).expandingTildeInPath
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory), isDirectory.boolValue {
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    var isRunning: Bool { source != nil }

    func start() {
        guard source == nil else { return }
        let directory = Self.screenshotDirectory
        self.directory = directory
        let descriptor = open(directory.path(percentEncoded: false), O_EVTONLY)
        guard descriptor >= 0 else { return }
        // Vorhandene Dateien nicht als neu melden
        seen = Set(Self.contents(of: directory).map(\.lastPathComponent))

        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scan() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func scan() {
        guard let directory else { return }
        for url in Self.contents(of: directory) where !seen.contains(url.lastPathComponent) {
            seen.insert(url.lastPathComponent)
            // Screenshots werden erst als versteckte Datei geschrieben und dann umbenannt
            guard !url.lastPathComponent.hasPrefix("."), Self.isScreenCapture(url) else { continue }
            let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            guard Date.now.timeIntervalSince(created) < 30 else { continue }
            onScreenshot(url)
        }
    }

    private static func contents(of directory: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey],
                                                      options: [.skipsHiddenFiles])) ?? []
    }

    /// macOS markiert Bildschirmfotos mit `kMDItemIsScreenCapture` – unabhängig von der Sprache des Dateinamens.
    static func isScreenCapture(_ url: URL) -> Bool {
        let name = "com.apple.metadata:kMDItemIsScreenCapture"
        let size = getxattr(url.path(percentEncoded: false), name, nil, 0, 0, 0)
        if size > 0 { return true }
        // Rückfall: übliche Dateinamen
        let file = url.lastPathComponent
        let isImage = ["png", "jpg", "jpeg", "heic", "tiff"].contains(url.pathExtension.lowercased())
        return isImage && (file.hasPrefix("Bildschirmfoto") || file.hasPrefix("Screenshot"))
    }
}
