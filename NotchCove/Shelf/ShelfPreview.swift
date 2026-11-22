import AppKit
import QuickLookThumbnailing
import Quartz

/// Vorschaubilder über QuickLook, im Speicher zwischengespeichert.
@Observable
final class ThumbnailCache {
    private(set) var images: [URL: NSImage] = [:]
    @ObservationIgnored private var pending: Set<URL> = []

    func image(for url: URL) -> NSImage? {
        if let image = images[url] { return image }
        load(url)
        return nil
    }

    private func load(_ url: URL) {
        guard !pending.contains(url) else { return }
        pending.insert(url)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 96, height: 96), scale: scale, representationTypes: .all
        )
        Task {
            let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            let image = representation?.nsImage ?? NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
            // Speicher begrenzen: bei zu vielen Vorschaubildern neu beginnen
            if images.count > 300 { images.removeAll() }
            images[url] = image
            pending.remove(url)
        }
    }

    func clear() {
        images.removeAll()
    }
}

/// QuickLook-Vorschau (Leertaste) für Einträge der Ablage.
final class QuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookController()
    private var urls: [URL] = []

    var isVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    func toggle(_ urls: [URL]) {
        if isVisible {
            QLPreviewPanel.shared().orderOut(nil)
            return
        }
        guard !urls.isEmpty else { return }
        self.urls = urls
        let panel = QLPreviewPanel.shared()!
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    /// Nach dem Schließen der Vorschau den Fokus an die vorherige App zurückgeben.
    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppModel.shared.appTracker.lastApp?.activate()
        }
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { urls.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { urls[index] as NSURL }
    }
}
