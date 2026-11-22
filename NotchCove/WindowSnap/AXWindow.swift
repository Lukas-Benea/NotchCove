import AppKit
import ApplicationServices

/// Dünne Hülle um ein Fenster einer anderen App (Accessibility-API).
/// Braucht das Recht „Bedienungshilfen“.
struct AXWindow {
    let element: AXUIElement
    let pid: pid_t

    /// Höhe des Hauptbildschirms – Bezug für die Koordinaten-Umrechnung
    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }

    // MARK: Finden

    /// Fenster unter einem Punkt (AppKit-Koordinaten).
    static func at(_ point: CGPoint) -> AXWindow? {
        let axPoint = SnapGeometry.toAX(point: point, primaryHeight: primaryHeight)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(axPoint.x), Float(axPoint.y), &element) == .success,
              let element else { return nil }
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        guard pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        if role(of: element) == kAXWindowRole as String { return AXWindow(element: element, pid: pid) }
        guard let window: AXUIElement = attribute(element, kAXWindowAttribute) else { return nil }
        return AXWindow(element: window, pid: pid)
    }

    static func focused(in app: NSRunningApplication?) -> AXWindow? {
        guard let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        guard let window: AXUIElement = attribute(appElement, kAXFocusedWindowAttribute) else { return nil }
        return AXWindow(element: window, pid: app.processIdentifier)
    }

    /// Alle normalen, nicht minimierten Fenster einer App.
    static func windows(of app: NSRunningApplication?) -> [AXWindow] {
        guard let app else { return [] }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        let elements: [AXUIElement] = attribute(appElement, kAXWindowsAttribute) ?? []
        return elements.map { AXWindow(element: $0, pid: app.processIdentifier) }
            .filter { !$0.isMinimized && $0.subrole == kAXStandardWindowSubrole as String }
    }

    // MARK: Eigenschaften

    var title: String {
        let title: String? = Self.attribute(element, kAXTitleAttribute)
        return title?.isEmpty == false ? title! : String(localized: "Ohne Titel")
    }

    var subrole: String? { Self.attribute(element, kAXSubroleAttribute) }
    var isMinimized: Bool { (Self.attribute(element, kAXMinimizedAttribute) as Bool?) ?? false }

    /// Stabile Kennung für „Zurück zur vorherigen Größe“
    var identity: Int { Int(CFHash(element)) }

    /// Rahmen in AppKit-Koordinaten
    var frame: CGRect? {
        guard let positionValue: AXValue = Self.attribute(element, kAXPositionAttribute),
              let sizeValue: AXValue = Self.attribute(element, kAXSizeAttribute) else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue, .cgPoint, &position)
        AXValueGetValue(sizeValue, .cgSize, &size)
        return SnapGeometry.fromAX(CGRect(origin: position, size: size), primaryHeight: Self.primaryHeight)
    }

    /// Position oben links (AX-Koordinaten) – für die Drag-Erkennung
    var axPosition: CGPoint? {
        guard let value: AXValue = Self.attribute(element, kAXPositionAttribute) else { return nil }
        var position = CGPoint.zero
        AXValueGetValue(value, .cgPoint, &position)
        return position
    }

    // MARK: Ändern

    /// Position → Größe → Position: manche Apps begrenzen die Größe abhängig von der Position.
    func setFrame(_ rect: CGRect) {
        let ax = SnapGeometry.toAX(rect, primaryHeight: Self.primaryHeight)
        var origin = ax.origin
        var size = ax.size
        guard let position = AXValueCreate(.cgPoint, &origin), let sizeValue = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, sizeValue)
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
    }

    func raise() {
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        NSRunningApplication(processIdentifier: pid)?.activate()
    }

    // MARK: Hilfen

    private static func role(of element: AXUIElement) -> String? {
        attribute(element, kAXRoleAttribute)
    }

    private static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success, let value else { return nil }
        return value as? T
    }
}

/// Wendet Layouts an und merkt sich die vorherige Größe.
final class WindowSnapper {
    private var previousFrames: [Int: CGRect] = [:]

    func screen(for window: AXWindow) -> NSScreen? {
        guard let frame = window.frame else { return NSScreen.main }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        return NSScreen.screen(containing: center)
            ?? NSScreen.screens.max { $0.frame.intersection(frame).area < $1.frame.intersection(frame).area }
    }

    /// Zielrahmen eines Layouts (für Vorschau und Anwenden).
    func targetFrame(for layout: SnapLayout, window: AXWindow?, on screen: NSScreen, gap: CGFloat) -> CGRect? {
        switch layout.target {
        case .area(let unit):
            return SnapGeometry.frame(for: unit, in: screen.visibleFrame, gap: gap)
        case .nextScreen:
            let screens = NSScreen.screens
            guard screens.count > 1, let index = screens.firstIndex(of: screen) else { return nil }
            let next = screens[(index + 1) % screens.count]
            let frame = window?.frame ?? SnapGeometry.centered(CGRect(x: 0, y: 0, width: 900, height: 600), in: screen.visibleFrame)
            return SnapGeometry.moved(frame, from: screen.visibleFrame, to: next.visibleFrame)
        }
    }

    @discardableResult
    func apply(_ layout: SnapLayout, to window: AXWindow, on screen: NSScreen? = nil, gap: CGFloat) -> Bool {
        guard let screen = screen ?? self.screen(for: window),
              let target = targetFrame(for: layout, window: window, on: screen, gap: gap) else { return false }
        setFrame(target, of: window)
        return true
    }

    func resize(_ window: AXWindow, by factor: CGFloat) {
        guard let frame = window.frame, let screen = screen(for: window) else { return }
        setFrame(SnapGeometry.resized(frame, by: factor, within: screen.visibleFrame), of: window)
    }

    func center(_ window: AXWindow) {
        guard let frame = window.frame, let screen = screen(for: window) else { return }
        setFrame(SnapGeometry.centered(frame, in: screen.visibleFrame), of: window)
    }

    func canRestore(_ window: AXWindow) -> Bool { previousFrames[window.identity] != nil }

    func restore(_ window: AXWindow) {
        guard let previous = previousFrames.removeValue(forKey: window.identity) else { return }
        window.setFrame(previous)
    }

    private func setFrame(_ frame: CGRect, of window: AXWindow) {
        if let current = window.frame { previousFrames[window.identity] = current }
        window.setFrame(frame)
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

/// Erkennt, dass ein Fenster gezogen wird (nicht Text markieren o. Ä.):
/// erst nach ≥ 3 Drag-Ereignissen und > 5 px Bewegung des Fensters.
final class WindowDragMonitor {
    var onMove: (CGPoint) -> Void = { _ in }
    var onEnd: (CGPoint, AXWindow) -> Void = { _, _ in }
    var onCancel: () -> Void = {}

    private var window: AXWindow?
    private var startPosition: CGPoint?
    private var dragEvents = 0
    private var isWindowDrag = false

    private lazy var monitor = EventMonitor(mask: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
        self?.handle(event)
    }

    var isRunning: Bool { monitor.isRunning }
    func start() { monitor.start() }
    func stop() { monitor.stop(); reset() }

    private func reset() {
        window = nil
        startPosition = nil
        dragEvents = 0
        isWindowDrag = false
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            reset()
        case .leftMouseDragged:
            dragEvents += 1
            if dragEvents == 1, AccessibilityPermission.isGranted, event.window == nil {
                window = AXWindow.at(NSEvent.mouseLocation)
                startPosition = window?.axPosition
            }
            if !isWindowDrag, dragEvents >= 3, let window, let start = startPosition, let now = window.axPosition,
               hypot(now.x - start.x, now.y - start.y) > 5 {
                isWindowDrag = true
            }
            if isWindowDrag { onMove(NSEvent.mouseLocation) }
        case .leftMouseUp:
            if isWindowDrag, let window { onEnd(NSEvent.mouseLocation, window) } else if isWindowDrag { onCancel() }
            reset()
        default:
            break
        }
    }
}
