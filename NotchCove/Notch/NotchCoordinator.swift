import AppKit
import Observation

/// Verwaltet die Inseln auf allen Bildschirmen und verteilt Maus-Ereignisse.
final class NotchCoordinator {
    private let settings: AppSettings
    private let modules: ModuleRegistry
    private var controllers: [String: NotchWindowController] = [:]
    private var screenObserver: NSObjectProtocol?

    private lazy var moveMonitor = EventMonitor(mask: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
        self?.handleMouseMoved()
    }
    private lazy var clickMonitor = EventMonitor(mask: [.leftMouseDown]) { [weak self] _ in
        self?.handleMouseDown()
    }
    private lazy var scrollMonitor = EventMonitor(mask: [.scrollWheel]) { [weak self] event in
        self?.handleScroll(event)
    }
    private let dragDetector = DragDetector()
    private let windowDragMonitor = WindowDragMonitor()
    private let snapPreview = SnapPreviewWindow()
    private let fullscreenMonitor = FullscreenMonitor()
    private var lastPreviewLayoutID: String?
    private var keyMonitor: Any?

    init(settings: AppSettings, modules: ModuleRegistry) {
        self.settings = settings
        self.modules = modules
    }

    func start() {
        rebuild()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }

        moveMonitor.start()
        clickMonitor.start()
        updateGestureMonitor()

        dragDetector.onDragMoved = { [weak self] point in
            self?.controllers.values.forEach { $0.viewModel.contentDragMoved(to: point) }
        }
        dragDetector.onDragEnded = { [weak self] in
            self?.controllers.values.forEach { $0.viewModel.contentDragEnded() }
        }
        updateDragDetector()

        // Tastatur nur im eigenen Panel (lokal, braucht kein Bedienungshilfen-Recht)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                guard let self else { return false }
                return self.controllers.values.contains { $0.keyDown(event, modules: self.modules) }
            }
            return handled ? nil : event
        }

        windowDragMonitor.onMove = { [weak self] point in self?.windowDragMoved(to: point) }
        windowDragMonitor.onEnd = { [weak self] point, window in self?.windowDragEnded(at: point, window: window) }
        windowDragMonitor.onCancel = { [weak self] in self?.cancelSnap() }
        updateWindowSnap()

        fullscreenMonitor.onChange = { [weak self] screens in
            self?.controllers.values.forEach { $0.viewModel.isFullscreen = screens.contains($0.screenID) }
        }
        fullscreenMonitor.start()
        observe({ [settings] in _ = settings.snapEnabled }, onChange: { [weak self] in self?.updateWindowSnap() })

        observe({ [settings] in _ = (settings.dropZoneLayout, settings.dropActionLayout, settings.dropActionPresentation) },
                onChange: { [weak self] in self?.updateDragDetector() })
        observe({ [modules] in _ = modules.layout },
                onChange: { [weak self] in self?.updateDragDetector() })

        observe({ [settings] in
            _ = (settings.displayMode, settings.specificScreenID, settings.floatingPosition,
                 settings.openWidth, settings.openHeight)
        }, onChange: { [weak self] in self?.rebuild() })

        observe({ [settings] in _ = settings.hideFromScreenCapture },
                onChange: { [weak self] in self?.controllers.values.forEach { $0.applyPrivacy() } })

        observe({ [settings] in _ = settings.gesturesEnabled },
                onChange: { [weak self] in self?.updateGestureMonitor() })
    }

    // MARK: Bildschirme

    private func targetScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        switch settings.displayMode {
        case .main:
            // „Hauptbildschirm“ = der mit der Menüleiste (screens[0]), nicht der mit Fokus
            return screens.first.map { [$0] } ?? []
        case .all:
            return screens
        case .mouse:
            return (NSScreen.screen(containing: NSEvent.mouseLocation) ?? screens.first).map { [$0] } ?? []
        case .specific:
            if let screen = NSScreen.screen(withUUID: settings.specificScreenID) { return [screen] }
            return screens.first.map { [$0] } ?? []
        }
    }

    func rebuild() {
        let targets = targetScreens()
        let targetIDs = Set(targets.map(\.uuidString))

        for (id, controller) in controllers where !targetIDs.contains(id) {
            controller.tearDown()
            controllers[id] = nil
        }
        for screen in targets {
            if let existing = controllers[screen.uuidString] {
                existing.layout(on: screen)
            } else {
                let controller = NotchWindowController(screen: screen, settings: settings, modules: modules)
                controller.viewModel.isFullscreen = fullscreenMonitor.fullscreenScreens.contains(screen.uuidString)
                controllers[screen.uuidString] = controller
            }
        }
    }

    func openAll() {
        controllers.values.forEach { $0.viewModel.open() }
    }

    func closeAll() {
        controllers.values.forEach { $0.viewModel.close() }
    }

    /// Insel auf dem Bildschirm mit dem Mauszeiger (sonst der ersten)
    private var activeController: NotchWindowController? {
        let location = NSEvent.mouseLocation
        let screenID = NSScreen.screen(containing: location)?.uuidString
        return controllers[screenID ?? ""] ?? controllers.values.first
    }

    /// Öffnet die Insel direkt in einem Modul (z. B. per Tastenkürzel).
    func openModule(_ id: String, keyboard: Bool) {
        guard let controller = activeController else { return }
        let viewModel = controller.viewModel
        viewModel.selectedModuleID = id
        viewModel.open()
        if keyboard {
            viewModel.requestKeyboard()
            (modules.module(withID: id) as? ClipboardModule)?.state.focusSearchRequest += 1
        }
    }

    func toggleIsland() {
        guard let viewModel = activeController?.viewModel else { return }
        viewModel.state == .opened ? viewModel.close() : viewModel.open()
    }

    // MARK: Ereignisse

    private func handleMouseMoved() {
        let location = NSEvent.mouseLocation
        if settings.displayMode == .mouse,
           let screen = NSScreen.screen(containing: location),
           controllers[screen.uuidString] == nil,
           controllers.values.allSatisfy({ $0.viewModel.state == .closed }) {
            rebuild()
        }
        controllers.values.forEach { $0.mouseMoved(to: location) }
    }

    private func handleMouseDown() {
        let location = NSEvent.mouseLocation
        controllers.values.forEach { $0.mouseDown(at: location) }
    }

    private func handleScroll(_ event: NSEvent) {
        let location = NSEvent.mouseLocation
        controllers.values.forEach { $0.scrolled(event, at: location) }
    }

    private func updateGestureMonitor() {
        settings.gesturesEnabled ? scrollMonitor.start() : scrollMonitor.stop()
    }

    // MARK: Window Snap

    private func updateWindowSnap() {
        settings.snapEnabled ? windowDragMonitor.start() : windowDragMonitor.stop()
    }

    var allSnapLayouts: [SnapLayout] {
        SnapLayout.builtIns + SnapLayoutGroup.barGroups(custom: settings.customSnapZones).flatMap(\.zones)
    }

    private func windowDragMoved(to point: CGPoint) {
        let screen = NSScreen.screen(containing: point)
        for controller in controllers.values {
            if controller.screenID == screen?.uuidString {
                controller.viewModel.windowDragMoved(to: point, holdDelay: settings.snapDelay)
                updatePreview(for: controller.viewModel, screen: screen)
            } else {
                controller.viewModel.endSnapMode()
            }
        }
    }

    private func updatePreview(for viewModel: NotchViewModel, screen: NSScreen?) {
        let id = viewModel.isSnapMode ? viewModel.hoveredSnapLayoutID : nil
        guard id != lastPreviewLayoutID else { return }
        lastPreviewLayoutID = id
        guard settings.snapShowPreview, let id, let screen,
              let layout = allSnapLayouts.first(where: { $0.id == id }),
              let frame = AppModel.shared.windowSnapper.targetFrame(for: layout, window: nil, on: screen, gap: settings.snapGap)
        else { return snapPreview.hide() }
        snapPreview.show(frame)
    }

    private func windowDragEnded(at point: CGPoint, window: AXWindow) {
        snapPreview.hide()
        lastPreviewLayoutID = nil
        let screen = NSScreen.screen(containing: point)
        for controller in controllers.values {
            guard let id = controller.viewModel.windowDragEnded(at: point),
                  let layout = allSnapLayouts.first(where: { $0.id == id }) else { continue }
            // Kurz warten, bis das System den Drag selbst abgeschlossen hat
            Task {
                try? await Task.sleep(for: .milliseconds(60))
                AppModel.shared.windowSnapper.apply(layout, to: window, on: screen, gap: self.settings.snapGap)
            }
        }
    }

    private func cancelSnap() {
        snapPreview.hide()
        lastPreviewLayoutID = nil
        controllers.values.forEach { $0.viewModel.endSnapMode() }
    }

    /// Tastenkürzel: Layout auf das vorderste Fenster anwenden.
    func snapFrontmostWindow(to layoutID: String) {
        guard AccessibilityPermission.isGranted else {
            return show(IslandMessage(text: String(localized: "Window Snap braucht das Recht „Bedienungshilfen“"), symbol: "hand.raised"))
        }
        guard let window = AXWindow.focused(in: NSWorkspace.shared.frontmostApplication) else { return }
        let snapper = AppModel.shared.windowSnapper
        switch layoutID {
        case "restore": snapper.restore(window)
        default:
            guard let layout = allSnapLayouts.first(where: { $0.id == layoutID }) else { return }
            snapper.apply(layout, to: window, gap: settings.snapGap)
        }
    }

    /// Drag-Erkennung nur, wenn es überhaupt eine Drop-Zone gibt (Akku).
    private func updateDragDetector() {
        let targets = DropTarget.current(settings: settings, shelfEnabled: modules.isEnabled(ShelfModule.moduleID))
        targets.isEmpty ? dragDetector.stop() : dragDetector.start()
    }

    /// Meldung auf der Insel unter dem Mauszeiger zeigen (sonst auf der ersten).
    func show(_ message: IslandMessage) {
        let location = NSEvent.mouseLocation
        let target = controllers.values.first { $0.contains(location) }
            ?? controllers.values.first { $0.viewModel.state == .opened }
            ?? controllers.values.first
        target?.viewModel.show(message)
    }
}

/// Ruft `onChange` jedes Mal auf, wenn sich eine in `track` gelesene Eigenschaft ändert.
func observe(_ track: @escaping @MainActor @Sendable () -> Void,
             onChange: @escaping @MainActor @Sendable () -> Void) {
    withObservationTracking {
        track()
    } onChange: {
        Task { @MainActor in
            onChange()
            observe(track, onChange: onChange)
        }
    }
}
