import AppKit
import Observation

enum NotchState: Equatable {
    /// Ruht in der Notch
    case closed
    /// Maus darüber: wächst leicht an
    case popping
    /// Ausgeklappt
    case opened
}

/// Zustand und Hover-Logik einer Insel auf einem Bildschirm.
@Observable
final class NotchViewModel {
    let screenID: String
    private let settings: AppSettings

    private(set) var state: NotchState = .closed
    private(set) var notch: NotchGeometry.Notch
    private(set) var alignment: IslandAlignment = .center
    var selectedModuleID: String?

    /// Ein Inhalt (Datei, Link, Text …) wird gerade über die Insel gezogen → Drop-Zonen zeigen
    private(set) var isDropMode = false
    /// Ein Eintrag wird gerade aus der Insel herausgezogen → offen lassen, keine Drop-Zonen
    var isDraggingOut = false {
        didSet { if !isDraggingOut { closeIfMouseOutside() } }
    }
    /// Kurze Meldung in der Insel (Fehler, Bestätigung)
    private(set) var message: IslandMessage?
    /// Panel nimmt gerade Tastatureingaben an (Leertaste, Umbenennen …)
    private(set) var wantsKeyboard = false
    /// Variante A: abgelegte Dateien warten auf die Wahl einer Aktion
    var pendingActions: PendingActions?
    /// Window Snap: Kachel-Leiste ist offen
    private(set) var isSnapMode = false
    /// Kachel unter dem Mauszeiger während eines Fenster-Drags
    var hoveredSnapLayoutID: String?
    /// Lage der Kacheln im Panel (oben-links-Koordinaten), für den Treffer-Test beim Ziehen
    @ObservationIgnored var snapTileFrames: [String: CGRect] = [:]

    /// Wird vom Controller gesetzt, damit das Panel die Maus durchlässt oder annimmt.
    @ObservationIgnored var onInteractiveRectChange: (() -> Void)?
    @ObservationIgnored var onKeyboardChange: ((Bool) -> Void)?
    /// Das Panel-NSView, z. B. als Anker für das Teilen-Menü
    @ObservationIgnored weak var hostView: NSView?
    @ObservationIgnored var panelFrame: CGRect = .zero

    @ObservationIgnored private var openTask: Task<Void, Never>?
    @ObservationIgnored private var closeTask: Task<Void, Never>?
    @ObservationIgnored private var lastHaptic: Date = .distantPast
    @ObservationIgnored private var scrollAccumulator: CGFloat = 0
    @ObservationIgnored private var horizontalAccumulator: CGFloat = 0
    @ObservationIgnored private var didSwipeThisGesture = false
    /// Waagrechter Wisch in der offenen Insel → an das aktive Modul
    @ObservationIgnored var onHorizontalSwipe: ((Int) -> Void)?
    @ObservationIgnored private var snapHoldTask: Task<Void, Never>?

    init(screenID: String, notch: NotchGeometry.Notch, settings: AppSettings) {
        self.screenID = screenID
        self.notch = notch
        self.settings = settings
    }

    // MARK: Größen

    var openSize: CGSize {
        NotchGeometry.openSize(width: settings.openWidth, height: settings.openHeight, notch: notch.size)
    }

    /// Auf diesem Bildschirm läuft eine App im Vollbild
    var isFullscreen = false

    /// Live Activity, die in der geschlossenen Notch erscheint – im Vollbild (Film, Spiel) keine,
    /// außer dem HUD (Lautstärke/Helligkeit), das man ja gerade selbst auslöst.
    var visibleActivity: LiveActivity? {
        guard let activity = AppModel.shared.liveActivities.current else { return nil }
        if isFullscreen, settings.hideActivitiesInFullscreen, activity.priority != .hud { return nil }
        return activity
    }

    /// Breite der Flügel neben der Notch, wenn eine Live Activity läuft
    var activityWings: CGFloat {
        visibleActivity == nil ? 0 : LiveActivityCenter.wingWidth * 2
    }

    var islandSize: CGSize { size(for: state) }

    func size(for state: NotchState) -> CGSize {
        var size: CGSize = switch state {
        case .closed: NotchGeometry.closedSize(notch: notch.size)
        case .popping: NotchGeometry.poppingSize(notch: notch.size)
        case .opened: openSize
        }
        if state != .opened { size.width += activityWings }
        return size
    }

    var headerHeight: CGFloat { max(notch.size.height, Tokens.Size.headerMinHeight) }

    func islandRect(for state: NotchState? = nil) -> CGRect {
        let size = size(for: state ?? self.state)
        return NotchGeometry.islandRect(panel: panelFrame, islandSize: size, alignment: alignment)
    }

    func update(notch: NotchGeometry.Notch, alignment: IslandAlignment, panelFrame: CGRect) {
        self.notch = notch
        self.alignment = alignment
        self.panelFrame = panelFrame
    }

    // MARK: Zustandswechsel

    func open() {
        cancelTimers()
        guard state != .opened else { return }
        if state == .closed { performHaptic() }
        state = .opened
        onInteractiveRectChange?()
    }

    func close() {
        cancelTimers()
        guard state != .closed else { return }
        state = .closed
        isDropMode = false
        pendingActions = nil
        isSnapMode = false
        hoveredSnapLayoutID = nil
        scrollAccumulator = 0
        releaseKeyboard()
        onInteractiveRectChange?()
    }

    // MARK: Drag & Drop

    /// Bereich, in dem ein Drag die Insel öffnet: so groß wie die offene Insel.
    var dropActivationZone: CGRect {
        islandRect(for: .opened).insetBy(dx: -Tokens.Size.hoverSlop, dy: -Tokens.Size.hoverSlop)
    }

    func contentDragMoved(to point: CGPoint) {
        guard !isDraggingOut else { return }
        if dropActivationZone.contains(point) {
            closeTask?.cancel()
            closeTask = nil
            if !isDropMode {
                isDropMode = true
                open()
            }
        } else if isDropMode, closeTask == nil {
            scheduleClose()
        }
    }

    func contentDragEnded() {
        guard isDropMode else { return }
        // Der Drop selbst wird kurz nach dem Loslassen verarbeitet
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.3))
            guard let self else { return }
            self.isDropMode = false
            self.closeIfMouseOutside()
        }
    }

    /// Nach einem Drop: Zonen ausblenden und den Inhalt zeigen.
    func dropFinished(showing moduleID: String?) {
        isDropMode = false
        if let moduleID { selectedModuleID = moduleID }
    }

    // MARK: Window Snap

    /// Bereich an der Notch, in dem ein gezogenes Fenster die Kachel-Leiste öffnet.
    var snapActivationZone: CGRect {
        let screenTop = panelFrame.maxY
        return SnapGeometry.activationZone(island: islandRect(for: .opened),
                                           screen: CGRect(x: panelFrame.minX, y: screenTop - 1000, width: panelFrame.width, height: 1000),
                                           menuBarHeight: notch.size.height)
    }

    /// Fenster wird gezogen: nach kurzem Halten an der Notch die Kacheln zeigen.
    func windowDragMoved(to point: CGPoint, holdDelay: Double) {
        if isSnapMode {
            hoveredSnapLayoutID = snapTileID(at: point)
            // Weit nach unten gezogen → Leiste wieder schließen
            if point.y < islandRect(for: .opened).minY - 80 { endSnapMode() }
            return
        }
        if snapActivationZone.contains(point) {
            guard snapHoldTask == nil else { return }
            snapHoldTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(holdDelay))
                guard !Task.isCancelled, let self else { return }
                self.isSnapMode = true
                self.open()
            }
        } else {
            snapHoldTask?.cancel()
            snapHoldTask = nil
        }
    }

    /// Fenster losgelassen. Gibt die gewählte Kachel zurück.
    func windowDragEnded(at point: CGPoint) -> String? {
        let chosen = isSnapMode ? snapTileID(at: point) : nil
        endSnapMode()
        return chosen
    }

    func endSnapMode() {
        snapHoldTask?.cancel()
        snapHoldTask = nil
        guard isSnapMode else { return }
        isSnapMode = false
        hoveredSnapLayoutID = nil
        close()
    }

    private func snapTileID(at point: CGPoint) -> String? {
        // Bildschirm → Panel (oben links)
        let local = CGPoint(x: point.x - panelFrame.minX, y: panelFrame.maxY - point.y)
        return snapTileFrames.first { $0.value.insetBy(dx: -3, dy: -3).contains(local) }?.key
    }

    #if DEBUG
    func debugSetSnapMode(_ on: Bool) { isSnapMode = on }
    /// Nur für Snapshots
    func debugSetDropMode(_ on: Bool) { isDropMode = on }
    #endif

    // MARK: Meldungen

    func show(_ message: IslandMessage) {
        self.message = message
        if state != .opened {
            state = .opened
            onInteractiveRectChange?()
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard let self, self.message?.id == message.id else { return }
            self.message = nil
            self.closeIfMouseOutside()
        }
    }

    // MARK: Tastatur

    func requestKeyboard() {
        guard !wantsKeyboard else { return }
        wantsKeyboard = true
        onKeyboardChange?(true)
    }

    func releaseKeyboard() {
        guard wantsKeyboard else { return }
        wantsKeyboard = false
        onKeyboardChange?(false)
    }

    func closeIfMouseOutside() {
        guard state == .opened, !isDropMode, !isDraggingOut, message == nil, !isSnapMode else { return }
        if !hoverZone(for: .opened).contains(NSEvent.mouseLocation) { scheduleClose() }
    }

    func toggle() {
        state == .opened ? close() : open()
    }

    private func pop() {
        guard state == .closed else { return }
        state = .popping
        performHaptic()
        onInteractiveRectChange?()
    }

    // MARK: Maus

    func mouseMoved(to point: CGPoint) {
        switch state {
        case .closed:
            if hoverZone(for: .closed).contains(point) {
                pop()
                scheduleOpenIfHovering()
            }
        case .popping:
            if !hoverZone(for: .popping).contains(point) {
                cancelTimers()
                state = .closed
                onInteractiveRectChange?()
            }
        case .opened:
            if hoverZone(for: .opened).contains(point) || isDraggingOut || message != nil || isSnapMode {
                closeTask?.cancel()
                closeTask = nil
            } else if closeTask == nil, !isDropMode {
                scheduleClose()
            }
        }
    }

    func mouseDown(at point: CGPoint) {
        switch state {
        case .closed, .popping:
            if hoverZone(for: state).contains(point) { open() }
        case .opened:
            if !islandRect(for: .opened).contains(point) { close() }
        }
    }

    func keyDown(_ event: NSEvent, module: (any NotchModule)?) -> Bool {
        if module?.handleKey(event, island: self) == true { return true }
        if event.keyCode == 53 { // Escape
            close()
            return true
        }
        return false
    }

    /// Zwei-Finger-Wisch: nach unten öffnet, nach oben schließt.
    func scrolled(_ event: NSEvent, at point: CGPoint) {
        guard settings.gesturesEnabled, event.hasPreciseScrollingDeltas else { return }
        if event.phase == .began {
            scrollAccumulator = 0
            horizontalAccumulator = 0
            didSwipeThisGesture = false
        }
        // Waagrecht (z. B. Musik vor/zurück) – nur in der offenen Insel, einmal pro Geste
        if state == .opened, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY),
           islandRect(for: .opened).contains(point) {
            horizontalAccumulator += event.scrollingDeltaX
            if !didSwipeThisGesture, abs(horizontalAccumulator) > 60 {
                didSwipeThisGesture = true
                onHorizontalSwipe?(horizontalAccumulator < 0 ? 1 : -1)
            }
            return
        }
        // Fingerrichtung: positiv = nach unten
        let fingerDown = event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY
        let threshold: CGFloat = 24

        switch state {
        case .closed, .popping:
            guard hoverZone(for: state).contains(point) else { return }
            scrollAccumulator += fingerDown
            if scrollAccumulator > threshold { open() }
        case .opened:
            guard islandRect(for: .opened).contains(point) else { return }
            scrollAccumulator += fingerDown
            if scrollAccumulator < -threshold * 1.5 { close() }
        }
        if event.phase == .ended || event.phase == .cancelled { scrollAccumulator = 0 }
    }

    /// Bereich, in dem die Maus als „über der Insel“ gilt.
    func hoverZone(for state: NotchState) -> CGRect {
        let rect = islandRect(for: state)
        let slop = Tokens.Size.hoverSlop
        // nach oben großzügig, damit die Bildschirmkante zählt
        return CGRect(x: rect.minX - slop, y: rect.minY - (state == .opened ? slop : 0),
                      width: rect.width + 2 * slop, height: rect.height + slop * 2)
    }

    // MARK: Timer

    private func scheduleOpenIfHovering() {
        guard settings.openTrigger == .hover else { return }
        openTask?.cancel()
        let delay = settings.hoverDelay
        openTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.state == .popping else { return }
            self.open()
        }
    }

    private func scheduleClose() {
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Tokens.Motion.closeDelay))
            guard !Task.isCancelled, let self else { return }
            self.close()
        }
    }

    private func cancelTimers() {
        openTask?.cancel()
        closeTask?.cancel()
        openTask = nil
        closeTask = nil
    }

    private func performHaptic() {
        guard settings.hapticsEnabled else { return }
        let now = Date()
        guard now.timeIntervalSince(lastHaptic) >= Tokens.Motion.hapticThrottle else { return }
        lastHaptic = now
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}
