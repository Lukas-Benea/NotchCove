import AppKit
import SwiftUI

/// AppKit-Ebene über einer Kachel: Klick, Doppelklick, Hover, Kontextmenü
/// und Herausziehen mehrerer Einträge gleichzeitig (als Stapel).
struct TileInteractionView: NSViewRepresentable {
    var onClick: (NSEvent.ModifierFlags) -> Void
    var onDoubleClick: () -> Void
    var onHover: (Bool) -> Void
    /// Was gezogen wird (Auswahl oder nur diese Kachel)
    var dragWriters: () -> [NSPasteboardWriting]
    var dragImage: () -> NSImage?
    var onDragStart: () -> Void
    var onDragEnd: (NSDragOperation) -> Void
    var menu: (NSView) -> NSMenu?

    func makeNSView(context: Context) -> TileNSView {
        let view = TileNSView()
        view.configuration = self
        return view
    }

    func updateNSView(_ view: TileNSView, context: Context) {
        view.configuration = self
    }
}

final class TileNSView: NSView, NSDraggingSource {
    var configuration: TileInteractionView?
    private var mouseDownEvent: NSEvent?
    private var didStartDrag = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { configuration?.onHover(true) }
    override func mouseExited(with event: NSEvent) { configuration?.onHover(false) }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        didStartDrag = false
        if event.clickCount == 2 { configuration?.onDoubleClick() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag, let start = mouseDownEvent, let configuration else { return }
        let distance = hypot(event.locationInWindow.x - start.locationInWindow.x,
                             event.locationInWindow.y - start.locationInWindow.y)
        guard distance > 3 else { return }
        let writers = configuration.dragWriters()
        guard !writers.isEmpty else { return }
        didStartDrag = true
        configuration.onDragStart()

        let image = configuration.dragImage() ?? NSImage(systemSymbolName: "doc", accessibilityDescription: nil)
        let items = writers.enumerated().map { index, writer in
            let item = NSDraggingItem(pasteboardWriter: writer)
            // leicht versetzt, damit mehrere Einträge als Stapel erscheinen
            let offset = CGFloat(min(index, 4)) * 4
            item.setDraggingFrame(bounds.offsetBy(dx: offset, dy: -offset), contents: image)
            return item
        }
        let session = beginDraggingSession(with: items, event: start, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .stack
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownEvent = nil }
        guard !didStartDrag, event.clickCount <= 1 else { return }
        configuration?.onClick(event.modifierFlags)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        configuration?.menu(self)
    }

    // MARK: NSDraggingSource

    nonisolated func draggingSession(_ session: NSDraggingSession,
                                     sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Nur kopieren: Originale werden nie verschoben
        .copy
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                                     operation: NSDragOperation) {
        MainActor.assumeIsolated {
            didStartDrag = false
            configuration?.onDragEnd(operation)
        }
    }
}

/// Menüpunkt mit Closure statt Target/Action.
func ClosureMenuItem(_ title: String, symbol: String? = nil, keyEquivalent: String = "",
                     handler: @escaping () -> Void) -> NSMenuItem {
    let action = MenuAction(handler: handler)
    let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: keyEquivalent)
    item.target = action
    item.representedObject = action // hält die Aktion am Leben
    if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    return item
}

private final class MenuAction: NSObject {
    let handler: () -> Void
    init(handler: @escaping () -> Void) { self.handler = handler }
    @objc func run() { handler() }
}
