import AppKit

nonisolated enum FullscreenLogic {
    /// Ein Fenster deckt den ganzen Bildschirm ab (inkl. Menüleiste) → Vollbild.
    static func isFullscreen(windowBounds: [CGRect], screen: CGRect, tolerance: CGFloat = 2) -> Bool {
        windowBounds.contains { bounds in
            abs(bounds.minX - screen.minX) <= tolerance && abs(bounds.minY - screen.minY) <= tolerance
                && abs(bounds.width - screen.width) <= tolerance && abs(bounds.height - screen.height) <= tolerance
        }
    }

    /// AppKit-Rahmen (unten links) → CoreGraphics-Fensterkoordinaten (oben links)
    static func cgFrame(of screen: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: screen.minX, y: primaryHeight - screen.maxY, width: screen.width, height: screen.height)
    }
}

/// Erkennt, auf welchen Bildschirmen die vorderste App im Vollbild läuft (Netflix, YouTube, Spiele …).
/// Liest nur Fenstergrößen – keine Inhalte, kein Bildschirmaufnahme-Recht nötig.
final class FullscreenMonitor {
    var onChange: (Set<String>) -> Void = { _ in }
    private(set) var fullscreenScreens: Set<String> = []
    private var observers: [NSObjectProtocol] = []

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleCheck() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck() }
        })
        check()
    }

    /// Nach einem Space-Wechsel läuft noch die Animation – kurz warten und zweimal prüfen.
    private func scheduleCheck() {
        Task { [weak self] in
            for delay in [0.4, 1.2] {
                try? await Task.sleep(for: .seconds(delay))
                self?.check()
            }
        }
    }

    func check() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return update([]) }

        let bounds: [CGRect] = list.compactMap { info in
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dictionary) else { return nil }
            return rect
        }
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        let screens = NSScreen.screens.filter {
            FullscreenLogic.isFullscreen(windowBounds: bounds, screen: FullscreenLogic.cgFrame(of: $0.frame, primaryHeight: primaryHeight))
        }
        update(Set(screens.map(\.uuidString)))
    }

    private func update(_ screens: Set<String>) {
        guard screens != fullscreenScreens else { return }
        fullscreenScreens = screens
        onChange(screens)
    }
}
