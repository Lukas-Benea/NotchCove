#if DEBUG
import AppKit

/// Getrennte Demo-Umgebung für Screenshots und GIFs:
/// eigene Einstellungen (eigene UserDefaults-Suite), Speicher nur im Arbeitsspeicher,
/// keine echte Musik, kein echter Verlauf, keine echten Fenster. Echte Daten werden nie gelesen oder geschrieben.
final class DemoEnvironment {
    let settings: AppSettings
    let shelf: ShelfStore
    let clipboard: ClipboardStore
    let notes: NotesStore
    let activities = LiveActivityCenter()
    let vault: VaultStore
    let modules: ModuleRegistry
    let dependencies: ModuleDependencies
    private let suiteName = "NotchCoveDemo-\(UUID().uuidString)"

    init() {
        let defaults = UserDefaults(suiteName: suiteName)!
        settings = AppSettings(defaults: defaults)
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        shelf = ShelfStore(inMemory: true, baseDirectory: base)
        clipboard = ClipboardStore(inMemory: true, baseDirectory: base)
        notes = NotesStore(baseDirectory: base, inMemory: true)
        vault = VaultStore(storage: InMemoryVaultStorage(), settings: settings)
        let shelfActions = ShelfActions(store: shelf)
        let tracker = FrontmostAppTracker() // nicht gestartet → keine echten Fenster
        dependencies = ModuleDependencies(
            settings: settings, shelf: shelf, shelfActions: shelfActions, clipboard: clipboard,
            paste: PasteService(store: clipboard, tracker: tracker), snapper: WindowSnapper(), tracker: tracker,
            nowPlaying: NowPlayingService(), calendar: CalendarService(), timer: TimerEngine(), notes: notes,
            activities: activities, vault: vault)
        modules = ModuleRegistry(modules: ModuleCatalog.make(dependencies), defaults: defaults, activate: false)
        fill(base: base)
    }

    private func fill(base: URL) {
        let notesFile = base.appendingPathComponent("Referat Notizen.txt")
        try? "Gliederung\n1. Einleitung".write(to: notesFile, atomically: true, encoding: .utf8)
        var drafts: [ShelfDraft] = [.file(notesFile), .link(URL(string: "https://developer.apple.com/documentation/swiftui")!),
                                    .text("Abgabe bis Freitag, 12:00 – Moodle-Kurs ITP"),
                                    .file(URL(fileURLWithPath: "/System/Applications/Notes.app"))]
        if let wallpaper = NSScreen.main.flatMap({ NSWorkspace.shared.desktopImageURL(for: $0) }) { drafts.insert(.file(wallpaper), at: 0) }
        shelf.add(drafts)

        for capture in [
            ClipCapture(kind: .color, text: "#0A84FF", sourceBundleID: "com.figma.Desktop", sourceAppName: "Figma"),
            ClipCapture(kind: .link, text: "https://developer.apple.com/documentation/swiftdata", sourceBundleID: "com.apple.Safari", sourceAppName: "Safari"),
            ClipCapture(kind: .text, text: "func greet(_ name: String) -> String {\n    return \"Hallo, \\(name)!\"\n}", sourceBundleID: "com.apple.dt.Xcode", sourceAppName: "Xcode"),
            ClipCapture(kind: .text, text: "Treffpunkt morgen um 8:15 vor dem Haupteingang.", sourceBundleID: "com.apple.MobileSMS", sourceAppName: "Nachrichten"),
        ] { clipboard.record(capture, maxCount: 1000, maxAge: nil) }
        clipboard.addSnippet(title: "Zusammenfassen", body: "Fasse den folgenden Text in drei Stichpunkten zusammen:\n\n{{text}}")

        notes.update(notes.notes[0].id, text: "Referat ITP: Folien bis Mittwoch\nMathe-Hausübung S. 112")
        settings.recentColors = ["#0A84FF", "#FF9F0A", "#30D158", "#BF5AF2", "#1C1C1E"]
        settings.bookmarks = [Bookmark.local(URL(fileURLWithPath: "/Applications")),
                              Bookmark.local(URL(fileURLWithPath: "/System/Applications/Notes.app")),
                              Bookmark.website(from: "developer.apple.com")!]
        for item in [VaultItem(title: "Beispiel-Shop", username: "demo@example.com", password: "t9#Vq2!mLx7@Rk4p",
                               website: "shop.example.com", totpSecret: "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ")] {
            try? vault.unlockWithoutPrompt()
            vault.save(item)
        }
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }
}
#endif
