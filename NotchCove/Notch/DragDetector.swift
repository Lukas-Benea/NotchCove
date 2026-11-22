import AppKit

/// Erkennt, dass irgendwo auf dem Mac ein Inhalt (Datei, Link, Text, Bild) gezogen wird –
/// noch bevor die Maus über dem Panel ist. So kann die Insel rechtzeitig aufgehen.
///
/// Trick: Beim Drücken den `changeCount` des Drag-Pasteboards merken. Ändert er sich
/// während des Ziehens und enthält er Inhalte, ist es ein echter Inhalts-Drag
/// (und kein Fenster-Verschieben oder Text-Markieren).
final class DragDetector {
    var onDragMoved: (CGPoint) -> Void = { _ in }
    var onDragEnded: () -> Void = {}

    private let pasteboard = NSPasteboard(name: .drag)
    private var changeCountAtMouseDown = 0
    private var isContentDrag = false

    private static let contentTypes: Set<NSPasteboard.PasteboardType> = [
        .fileURL, .URL, .string, .png, .tiff, .pdf,
        NSPasteboard.PasteboardType("NSFilenamesPboardType"),
        NSPasteboard.PasteboardType("public.image"),
    ]

    private lazy var monitor = EventMonitor(mask: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
        self?.handle(event)
    }

    var isRunning: Bool { monitor.isRunning }

    func start() { monitor.start() }

    func stop() {
        monitor.stop()
        isContentDrag = false
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            changeCountAtMouseDown = pasteboard.changeCount
            isContentDrag = false
        case .leftMouseDragged:
            if !isContentDrag, pasteboard.changeCount != changeCountAtMouseDown, hasContent() {
                isContentDrag = true
            }
            if isContentDrag { onDragMoved(NSEvent.mouseLocation) }
        case .leftMouseUp:
            if isContentDrag {
                isContentDrag = false
                onDragEnded()
            }
        default:
            break
        }
    }

    private func hasContent() -> Bool {
        guard let types = pasteboard.types else { return false }
        return !Self.contentTypes.isDisjoint(with: types)
    }
}
