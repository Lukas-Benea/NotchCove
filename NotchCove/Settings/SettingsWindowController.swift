import AppKit
import SwiftUI

/// Eigenes Einstellungsfenster. Solange es offen ist, erscheint die App
/// im Dock und im App-Umschalter, danach wieder nur in der Menüleiste.
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private let router: SettingsRouter

    private init() {
        let model = AppModel.shared
        let router = SettingsRouter()
        self.router = router
        let hosting = NSHostingController(rootView: SettingsView(settings: model.settings, modules: model.modules,
                                                                 router: router))
        let window = NSWindow(contentViewController: hosting)
        window.title = String(localized: "\(AppInfo.name) – Einstellungen")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = false
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 780, height: 560))
        window.contentMinSize = NSSize(width: 680, height: 440)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("SettingsWindow")
        super.init(window: window)
        window.delegate = self
        if window.frame.origin == .zero { window.center() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(page: SettingsPage) {
        router.page = page
        show()
    }

    func show() {
        NSApp.setActivationPolicy(.regular)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
