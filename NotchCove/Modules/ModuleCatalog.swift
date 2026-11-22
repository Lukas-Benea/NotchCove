/// Abhängigkeiten der Module (Dienste, die mehrere Module teilen).
struct ModuleDependencies {
    var settings: AppSettings
    var shelf: ShelfStore
    var shelfActions: ShelfActions
    var clipboard: ClipboardStore
    var paste: PasteService
    var snapper: WindowSnapper
    var tracker: FrontmostAppTracker
    var nowPlaying: NowPlayingService
    var calendar: CalendarService
    var timer: TimerEngine
    var notes: NotesStore
    var activities: LiveActivityCenter
    var vault: VaultStore
}

/// Alle verfügbaren Module. Neue Module werden hier eingetragen.
enum ModuleCatalog {
    static func make(_ d: ModuleDependencies) -> [any NotchModule] {
        [
            DashboardModule(settings: d.settings, music: d.nowPlaying, calendar: d.calendar, timer: d.timer, notes: d.notes),
            ShelfModule(store: d.shelf, actions: d.shelfActions, settings: d.settings),
            ClipboardModule(store: d.clipboard, paste: d.paste, settings: d.settings, shelf: d.shelf),
            WindowsModule(snapper: d.snapper, tracker: d.tracker, settings: d.settings),
            MusicModule(service: d.nowPlaying, activities: d.activities),
            CalendarModule(service: d.calendar),
            TimerModule(engine: d.timer, activities: d.activities),
            NotesModule(store: d.notes),
            ColorPickerModule(settings: d.settings, paste: d.paste),
            CameraModule(),
            StatsModule(),
            BookmarksModule(settings: d.settings),
            PasswordsModule(vault: d.vault, settings: d.settings) { message in
                AppModel.shared.coordinator?.show(message)
            },
        ]
    }
}
