import Foundation
import KeyboardShortcuts
import Observation

/// Hält die app-weiten Objekte zusammen.
@Observable
final class AppModel {
    static let shared = AppModel()

    let settings: AppSettings
    let shelf: ShelfStore
    let shelfActions: ShelfActions
    let clipboard: ClipboardStore
    let appTracker = FrontmostAppTracker()
    let pasteService: PasteService
    let dropActions: DropActionRunner
    let windowSnapper = WindowSnapper()
    let liveActivities = LiveActivityCenter()
    let nowPlaying = NowPlayingService()
    let calendar = CalendarService()
    let timer = TimerEngine()
    let notes: NotesStore
    let vault: VaultStore
    let modules: ModuleRegistry
    @ObservationIgnored private(set) var profileManager: ProfileManager!
    @ObservationIgnored private var systemEvents: SystemEventsMonitor?
    @ObservationIgnored private var hud: HUDController?
    @ObservationIgnored private(set) var coordinator: NotchCoordinator?

    private init() {
        settings = AppSettings()
        shelf = ShelfStore(inMemory: AppInfo.isRunningTests)
        shelfActions = ShelfActions(store: shelf)
        clipboard = ClipboardStore(inMemory: AppInfo.isRunningTests)
        pasteService = PasteService(store: clipboard, tracker: appTracker)
        dropActions = DropActionRunner(settings: settings, shelf: shelf)
        notes = NotesStore(inMemory: AppInfo.isRunningTests)
        // Tests und Vorschau nie mit dem echten Tresor
        vault = VaultStore(storage: AppInfo.isRunningTests ? InMemoryVaultStorage()
                                                            : KeychainVaultStorage(service: "\(AppInfo.bundleID).vault"),
                           settings: settings)
        modules = ModuleRegistry(modules: ModuleCatalog.make(ModuleDependencies(
            settings: settings, shelf: shelf, shelfActions: shelfActions, clipboard: clipboard, paste: pasteService,
            snapper: windowSnapper, tracker: appTracker, nowPlaying: nowPlaying, calendar: calendar, timer: timer,
            notes: notes, activities: liveActivities, vault: vault)))
        profileManager = ProfileManager(settings: settings)
    }

    /// Für Katalog und Snapshots
    var dependencies: ModuleDependencies {
        ModuleDependencies(settings: settings, shelf: shelf, shelfActions: shelfActions, clipboard: clipboard,
                           paste: pasteService, snapper: windowSnapper, tracker: appTracker, nowPlaying: nowPlaying,
                           calendar: calendar, timer: timer, notes: notes, activities: liveActivities, vault: vault)
    }

    func start() {
        guard coordinator == nil else { return }
        let coordinator = NotchCoordinator(settings: settings, modules: modules)
        self.coordinator = coordinator
        shelfActions.report = { [weak coordinator] message in coordinator?.show(message) }
        pasteService.report = { [weak coordinator] message in coordinator?.show(message) }
        pasteService.closeIsland = { [weak coordinator] in coordinator?.closeAll() }
        dropActions.report = { [weak coordinator] message in coordinator?.show(message) }
        appTracker.start()
        coordinator.start()
        registerShortcuts(coordinator)

        timer.onFinish = { [weak coordinator] text in coordinator?.show(IslandMessage(text: text, symbol: "timer")) }
        liveActivities.isEnabled = settings.liveActivitiesEnabled
        observe({ [settings] in _ = settings.liveActivitiesEnabled },
                onChange: { [weak self] in self?.liveActivities.isEnabled = self?.settings.liveActivitiesEnabled ?? true })
        let events = SystemEventsMonitor(center: liveActivities, settings: settings)
        events.start()
        systemEvents = events
        let hud = HUDController(center: liveActivities)
        self.hud = hud
        updateHUD()
        observe({ [settings] in _ = settings.hudEnabled }, onChange: { [weak self] in self?.updateHUD() })
        profileManager.start()

        if !settings.onboardingCompleted, UserDefaults.standard.string(forKey: "debugExportSnapshots") == nil {
            OnboardingWindowController.shared.show()
        }

        #if DEBUG
        // Für Screenshots: `-debugOpenOnLaunch YES` öffnet die Insel direkt nach dem Start.
        if UserDefaults.standard.bool(forKey: "debugOpenClipboard") {
            coordinator.openModule(ClipboardModule.moduleID, keyboard: false)
        }
        if UserDefaults.standard.bool(forKey: "debugOpenOnLaunch") {
            coordinator.openAll()
        }
        SnapshotExporter.runIfRequested()
        if UserDefaults.standard.bool(forKey: "debugShowSettings") {
            SettingsWindowController.shared.show()
        }
        #endif
    }

    private func registerShortcuts(_ coordinator: NotchCoordinator) {
        KeyboardShortcuts.onKeyUp(for: .openClipboard) { [weak coordinator] in
            coordinator?.openModule(ClipboardModule.moduleID, keyboard: true)
        }
        KeyboardShortcuts.onKeyUp(for: .toggleIsland) { [weak coordinator] in
            coordinator?.toggleIsland()
        }
        KeyboardShortcuts.onKeyUp(for: .togglePrivateMode) { [settings, weak coordinator] in
            settings.clipboardPaused.toggle()
            coordinator?.show(IslandMessage(
                text: settings.clipboardPaused ? String(localized: "Privat-Modus an") : String(localized: "Privat-Modus aus"),
                symbol: settings.clipboardPaused ? "eye.slash" : "eye"
            ))
        }
        let snaps: [(KeyboardShortcuts.Name, String)] = [
            (.snapLeft, SnapLayout.leftHalf.id), (.snapRight, SnapLayout.rightHalf.id),
            (.snapMaximize, SnapLayout.maximize.id), (.snapCenter, SnapLayout.center.id), (.snapRestore, "restore"),
        ]
        for (name, layoutID) in snaps {
            KeyboardShortcuts.onKeyDown(for: name) { [weak coordinator] in
                coordinator?.snapFrontmostWindow(to: layoutID)
            }
        }
        KeyboardShortcuts.onKeyUp(for: .pasteNextFromStack) { [modules] in
            (modules.module(withID: ClipboardModule.moduleID) as? ClipboardModule)?.pasteNextFromStack()
        }
    }

    /// HUD-Ersatz nur, wenn eingeschaltet und das Recht erteilt ist.
    func updateHUD() {
        guard let hud else { return }
        if settings.hudEnabled, AccessibilityPermission.isGranted { hud.start() } else { hud.stop() }
    }
}
