#if DEBUG
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Nur für Entwicklung: rendert Insel und Einstellungen in jedem Theme als PNG,
/// ohne Bildschirmaufnahme-Recht. Start mit `-debugExportSnapshots <Ordner>`.
enum SnapshotExporter {
    static func runIfRequested() {
        if let path = UserDefaults.standard.string(forKey: "debugExportGIFs") {
            let dir = URL(fileURLWithPath: path, isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            exportGIFs(to: dir)
            NSApp.terminate(nil)
            return
        }
        guard let path = UserDefaults.standard.string(forKey: "debugExportSnapshots") else { return }
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Nie echte Daten: eigene Demo-Umgebung
        let model = DemoEnvironment()
        let wallpaper = NSScreen.main.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }.flatMap(NSImage.init(contentsOf:))

        let originalTheme = model.settings.theme
        for theme in NotchTheme.allCases {
            for appearance in [NSAppearance.Name.darkAqua, .aqua] where theme == .automatic || theme == .glass || appearance == .darkAqua {
                model.settings.theme = theme
                for moduleID in ["overview", "shelf"] {
                    let view = IslandSnapshot(settings: model.settings, modules: model.modules,
                                              moduleID: moduleID, wallpaper: wallpaper, open: true)
                    let suffix = appearance == .aqua ? "-light-system" : ""
                    render(view, size: CGSize(width: 760, height: 250), appearance: appearance,
                           to: dir.appendingPathComponent("island-\(theme.rawValue)-\(moduleID)\(suffix).png"))
                }
            }
        }
        model.settings.theme = originalTheme
        render(IslandSnapshot(settings: model.settings, modules: model.modules, moduleID: "overview",
                              wallpaper: wallpaper, open: false),
               size: CGSize(width: 760, height: 120), appearance: .darkAqua,
               to: dir.appendingPathComponent("island-closed.png"))

        // Ablage mit Beispieldaten und Drop-Zonen
        let demoBase = FileManager.default.temporaryDirectory.appendingPathComponent("NotchCoveDemo-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: demoBase, withIntermediateDirectories: true)
        let demoStore = ShelfStore(inMemory: true, baseDirectory: demoBase)
        let notes = demoBase.appendingPathComponent("Referat Notizen.txt")
        try? "Gliederung\n1. Einleitung".write(to: notes, atomically: true, encoding: .utf8)
        var drafts: [ShelfDraft] = [.file(notes), .link(URL(string: "https://developer.apple.com/documentation/swiftui")!),
                                    .text("Abgabe bis Freitag, 12:00 – Moodle-Kurs ITP"),
                                    .file(URL(fileURLWithPath: "/System/Applications/Notes.app"))]
        if let wallpaperURL = NSScreen.main.flatMap({ NSWorkspace.shared.desktopImageURL(for: $0) }) {
            drafts.insert(.file(wallpaperURL), at: 0)
        }
        demoStore.add(drafts)
        let demoDefaults = UserDefaults(suiteName: "NotchCoveDemo-\(UUID().uuidString)")!
        let demoShelf = ShelfModule(store: demoStore, actions: ShelfActions(store: demoStore), settings: model.settings)
        // Zwischenablage mit Beispieldaten
        let demoClipStore = ClipboardStore(inMemory: true, baseDirectory: demoBase)
        let demoPaste = PasteService(store: demoClipStore, tracker: FrontmostAppTracker())
        let demoClipboard = ClipboardModule(store: demoClipStore, paste: demoPaste, settings: model.settings, shelf: demoStore)
        var captures: [ClipCapture] = [
            ClipCapture(kind: .files, text: "/System/Applications/Notes.app", sourceBundleID: "com.apple.finder", sourceAppName: "Finder"),
            ClipCapture(kind: .color, text: "#0A84FF", sourceBundleID: "com.figma.Desktop", sourceAppName: "Figma"),
            ClipCapture(kind: .link, text: "https://developer.apple.com/documentation/swiftdata", sourceBundleID: "com.apple.Safari", sourceAppName: "Safari"),
            ClipCapture(kind: .text, text: "func greet(_ name: String) -> String {\n    let message = \"Hallo, \\(name)!\"\n    return message\n}",
                        sourceBundleID: "com.apple.dt.Xcode", sourceAppName: "Xcode"),
            ClipCapture(kind: .text, text: "Treffpunkt morgen um 8:15 vor dem Haupteingang, bitte Laptop und Ladekabel mitnehmen.",
                        sourceBundleID: "com.apple.MobileSMS", sourceAppName: "Nachrichten"),
        ]
        if let url = NSScreen.main.flatMap({ NSWorkspace.shared.desktopImageURL(for: $0) }),
           let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            captures.insert(ClipCapture(kind: .image, pngData: png, sourceBundleID: "com.apple.screencaptureui",
                                        sourceAppName: "Bildschirmfoto"), at: 2)
        }
        for capture in captures { demoClipStore.record(capture, maxCount: 1000, maxAge: nil) }
        if let pinned = demoClipStore.entries.first(where: { $0.kind == .text && $0.format == .plain }) {
            demoClipStore.togglePin([pinned.id])
        }
        demoClipStore.addSnippet(title: "Zusammenfassen", body: "Fasse den folgenden Text in drei Stichpunkten zusammen:\n\n{{text}}")
        demoClipStore.addSnippet(title: "E-Mail-Signatur", body: "Liebe Grüße\nLukas")
        demoClipStore.addSnippet(title: "Code erklären", body: "Erkläre diesen Code Schritt für Schritt:\n\n{{text}}")
        demoClipboard.state.cursor = demoClipStore.entries.first?.id

        var demoDependencies = model.dependencies
        demoDependencies.shelf = demoStore
        demoDependencies.shelfActions = ShelfActions(store: demoStore)
        demoDependencies.clipboard = demoClipStore
        demoDependencies.paste = demoPaste
        let demoModules = ModuleRegistry(modules: ModuleCatalog.make(demoDependencies)
                                            .map { module -> any NotchModule in
                                                if module.id == ShelfModule.moduleID { return demoShelf }
                                                if module.id == ClipboardModule.moduleID { return demoClipboard }
                                                return module
                                            },
                                         defaults: demoDefaults, activate: false)
        demoShelf.selection.selected = Set(demoStore.items.prefix(1).map(\.id))
        for item in demoStore.items { if let url = demoStore.fileURL(for: item) { _ = demoShelf.thumbnails.image(for: url) } }
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))

        let dropIsland = NotchViewModel(screenID: "demo", notch: .init(size: CGSize(width: 185, height: 32), isPhysical: true),
                                        settings: model.settings)
        dropIsland.debugSetDropMode(true)
        for theme in [NotchTheme.black, .chrome, .light] {
            model.settings.theme = theme
            render(IslandSnapshot(settings: model.settings, modules: demoModules, moduleID: ShelfModule.moduleID,
                                  wallpaper: wallpaper, open: true),
                   size: CGSize(width: 760, height: 250), appearance: .darkAqua,
                   to: dir.appendingPathComponent("shelf-\(theme.rawValue).png"))
            demoClipboard.state.mode = .history
            render(IslandSnapshot(settings: model.settings, modules: demoModules, moduleID: ClipboardModule.moduleID,
                                  wallpaper: wallpaper, open: true),
                   size: CGSize(width: 760, height: 250), appearance: .darkAqua,
                   to: dir.appendingPathComponent("clipboard-\(theme.rawValue).png"))
            demoClipboard.state.mode = .snippets
            render(IslandSnapshot(settings: model.settings, modules: demoModules, moduleID: ClipboardModule.moduleID,
                                  wallpaper: wallpaper, open: true),
                   size: CGSize(width: 760, height: 250), appearance: .darkAqua,
                   to: dir.appendingPathComponent("snippets-\(theme.rawValue).png"))
            render(IslandSnapshot(settings: model.settings, modules: demoModules, moduleID: ShelfModule.moduleID,
                                  wallpaper: wallpaper, open: true, island: dropIsland),
                   size: CGSize(width: 760, height: 250), appearance: .darkAqua,
                   to: dir.appendingPathComponent("dropzones-\(theme.rawValue).png"))
        }
        // Phase 4: Aktionen, Snap-Leiste, Fenster-Tab
        let pngA = demoBase.appendingPathComponent("Urlaub.png")
        if let url = NSScreen.main.flatMap({ NSWorkspace.shared.desktopImageURL(for: $0) }),
           let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation {
            try? NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?.write(to: pngA)
        }
        let pendingInputs = [ActionInput(url: pngA, isTemporary: false)]
        let actionIsland = NotchViewModel(screenID: "demo", notch: .init(size: CGSize(width: 185, height: 32), isPhysical: true),
                                          settings: model.settings)
        actionIsland.pendingActions = PendingActions(inputs: pendingInputs,
                                                     applicable: DropActionRunner(settings: model.settings, shelf: model.shelf).applicableActions(for: pendingInputs))
        let snapIsland = NotchViewModel(screenID: "demo", notch: .init(size: CGSize(width: 185, height: 32), isPhysical: true),
                                        settings: model.settings)
        snapIsland.debugSetSnapMode(true)
        snapIsland.hoveredSnapLayoutID = SnapLayout.leftHalf.id
        let originalPresentation = model.settings.dropActionPresentation
        for theme in [NotchTheme.black, .chrome, .light] {
            model.settings.theme = theme
            render(IslandSnapshot(settings: model.settings, modules: demoModules, moduleID: ShelfModule.moduleID,
                                  wallpaper: wallpaper, open: true, island: actionIsland),
                   size: CGSize(width: 760, height: 250), appearance: .darkAqua,
                   to: dir.appendingPathComponent("actions-\(theme.rawValue).png"))
            render(IslandSnapshot(settings: model.settings, modules: demoModules, moduleID: ShelfModule.moduleID,
                                  wallpaper: wallpaper, open: true, island: snapIsland),
                   size: CGSize(width: 760, height: 250), appearance: .darkAqua,
                   to: dir.appendingPathComponent("snapbar-\(theme.rawValue).png"))
            render(IslandSnapshot(settings: model.settings, modules: demoModules, moduleID: WindowsModule.moduleID,
                                  wallpaper: wallpaper, open: true),
                   size: CGSize(width: 760, height: 250), appearance: .darkAqua,
                   to: dir.appendingPathComponent("windows-\(theme.rawValue).png"))
            model.settings.dropActionPresentation = .separate
            render(IslandSnapshot(settings: model.settings, modules: demoModules, moduleID: ShelfModule.moduleID,
                                  wallpaper: wallpaper, open: true, island: dropIsland),
                   size: CGSize(width: 760, height: 250), appearance: .darkAqua,
                   to: dir.appendingPathComponent("dropzones-separate-\(theme.rawValue).png"))
            model.settings.dropActionPresentation = originalPresentation
        }

        // Phase 5: neue Module + Live Activity in der geschlossenen Notch
        RunLoop.current.run(until: Date().addingTimeInterval(2.5)) // Musikdaten abwarten
        for theme in [NotchTheme.black, .chrome, .light] {
            model.settings.theme = theme
            for id in ["overview", MusicModule.moduleID, CalendarModule.moduleID, TimerModule.moduleID, NotesModule.moduleID,
                       ColorPickerModule.moduleID, StatsModule.moduleID, BookmarksModule.moduleID] {
                render(IslandSnapshot(settings: model.settings, modules: model.modules, moduleID: id,
                                      wallpaper: wallpaper, open: true),
                       size: CGSize(width: 760, height: 250), appearance: .darkAqua,
                       to: dir.appendingPathComponent("p5-\(id)-\(theme.rawValue).png"))
            }
        }
        model.settings.theme = .black
        let demoActivity = model.activities.current ?? LiveActivity(
            id: "demo", priority: .music,
            leading: AnyView(ArtworkView(image: nil, size: 22, radius: 6)),
            trailing: AnyView(AudioBars(isPlaying: true, barCount: 4, height: 14)), expiresAt: nil)
        render(IslandSnapshot(settings: model.settings, modules: model.modules, moduleID: "overview",
                              wallpaper: wallpaper, open: false, activity: demoActivity),
               size: CGSize(width: 760, height: 120), appearance: .darkAqua,
               to: dir.appendingPathComponent("p5-closed-activity.png"))

        // Phase 6: Passwörter – nur erfundene Testdaten, nie der echte Tresor
        let testItems = [
            VaultItem(title: "Beispiel-Shop", username: "demo@example.com", password: "t9#Vq2!mLx7@Rk4p",
                      website: "shop.example.com", totpSecret: "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"),
            VaultItem(title: "Test-Forum", username: "demo_user", password: "Gleich#Passwort1", website: "forum.example.org"),
            VaultItem(title: "Test-Mail", username: "demo@example.org", password: "Gleich#Passwort1", website: "mail.example.org"),
            VaultItem(title: "Testkonto WLAN", password: "123456"),
        ]
        let testVault = VaultStore(storage: InMemoryVaultStorage(testItems), settings: model.settings)
        let lockedVault = VaultStore(storage: InMemoryVaultStorage(), settings: model.settings)
        try? testVault.unlockWithoutPrompt()
        let unlockedModule = PasswordsModule(vault: testVault, settings: model.settings) { _ in }
        unlockedModule.state.selectedID = testItems[0].id
        let lockedModule = PasswordsModule(vault: lockedVault, settings: model.settings) { _ in }
        let generatorModule = PasswordsModule(vault: testVault, settings: model.settings) { _ in }
        generatorModule.state.showGenerator = true
        let editorModule = PasswordsModule(vault: testVault, settings: model.settings) { _ in }
        editorModule.state.editing = testItems[0]
        func registry(_ module: PasswordsModule) -> ModuleRegistry {
            ModuleRegistry(modules: ModuleCatalog.make(model.dependencies).map {
                $0.id == PasswordsModule.moduleID ? module : $0
            }, defaults: demoDefaults, activate: false)
        }
        for theme in [NotchTheme.black, .chrome, .light] {
            model.settings.theme = theme
            for (name, module) in [("unlocked", unlockedModule), ("locked", lockedModule),
                                   ("generator", generatorModule), ("editor", editorModule)] {
                render(IslandSnapshot(settings: model.settings, modules: registry(module), moduleID: PasswordsModule.moduleID,
                                      wallpaper: wallpaper, open: true),
                       size: CGSize(width: 760, height: 250), appearance: .darkAqua,
                       to: dir.appendingPathComponent("p6-\(name)-\(theme.rawValue).png"))
            }
        }
        model.settings.theme = originalTheme

        let emptyStore = ShelfStore(inMemory: true, baseDirectory: demoBase.appendingPathComponent("empty"))
        let emptyShelf = ShelfModule(store: emptyStore, actions: ShelfActions(store: emptyStore), settings: model.settings)
        let emptyModules = ModuleRegistry(modules: [emptyShelf], defaults: demoDefaults, activate: false)
        model.settings.theme = .black
        render(IslandSnapshot(settings: model.settings, modules: emptyModules, moduleID: ShelfModule.moduleID,
                              wallpaper: wallpaper, open: true),
               size: CGSize(width: 760, height: 250), appearance: .darkAqua,
               to: dir.appendingPathComponent("shelf-empty.png"))
        model.settings.theme = originalTheme

        for page in [SettingsPage.passwords, SettingsPage.dashboard, .profiles, .modules, SettingsPage.windowSnap, SettingsPage.clipboard, .shortcuts, .shelf, .dropActions, SettingsPage.general, .appearance, .screens, .hover, .modules, .privacy, .clipboard] {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let view = SettingsView(settings: model.settings, modules: model.modules, initialPage: page)
                render(view, size: CGSize(width: 780, height: 560), appearance: appearance,
                       to: dir.appendingPathComponent("settings-\(page.rawValue)-\(appearance == .aqua ? "light" : "dark").png"))
            }
        }
        NSApp.terminate(nil)
    }

    /// Rendert eine Ansicht zu einem Bild (ohne Bildschirmaufnahme-Recht).
    static func image(_ view: some View, size: CGSize, appearance: NSAppearance.Name) -> CGImage? {
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = CGRect(origin: .zero, size: size)
        window.contentView = hosting
        window.orderFrontRegardless()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.12))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        window.orderOut(nil)
        return rep.cgImage
    }

    /// GIF aus Einzelbildern (verkleinert auf `width`).
    static func writeGIF(_ frames: [(CGImage, Double)], width: Int, to url: URL) {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else { return }
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (image, delay) in frames {
            let height = Int(Double(image.height) * Double(width) / Double(image.width))
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let scaled = context.makeImage() else { continue }
            CGImageDestinationAddImage(destination, scaled,
                                       [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        CGImageDestinationFinalize(destination)
    }

    /// `-debugExportGIFs <Ordner>`: Öffnen der Insel, Module, Themes als GIF.
    static func exportGIFs(to dir: URL) {
        let model = DemoEnvironment()
        let wallpaper = NSScreen.main.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }.flatMap(NSImage.init(contentsOf:))
        let size = CGSize(width: 760, height: 250)
        model.settings.theme = .black

        // 1) Insel öffnet sich (Feder-Kurve)
        var frames: [(CGImage, Double)] = []
        let steps = 18
        for step in 0...steps {
            let t = Double(step) / Double(steps)
            let eased = 1 - pow(1 - t, 3) * cos(t * .pi * 0.6) // leichtes Nachfedern
            if let frame = image(GrowingIsland(settings: model.settings, modules: model.modules, progress: min(max(eased, 0), 1.04),
                                               wallpaper: wallpaper), size: size, appearance: .darkAqua) {
                frames.append((frame, step == 0 ? 0.8 : 0.03))
            }
        }
        if let last = frames.last { frames.append((last.0, 1.6)) }
        writeGIF(frames + frames.reversed().map { ($0.0, 0.03) }, width: 760, to: dir.appendingPathComponent("open.gif"))

        // 2) Module durchschalten
        frames = []
        for id in ["overview", ShelfModule.moduleID, ClipboardModule.moduleID, MusicModule.moduleID, TimerModule.moduleID,
                   PasswordsModule.moduleID] {
            if let frame = image(IslandSnapshot(settings: model.settings, modules: model.modules, moduleID: id,
                                                wallpaper: wallpaper, open: true), size: size, appearance: .darkAqua) {
                frames.append((frame, 1.4))
            }
        }
        writeGIF(frames, width: 760, to: dir.appendingPathComponent("modules.gif"))

        // 3) Themes
        frames = []
        for theme in [NotchTheme.black, .chrome, .light] {
            model.settings.theme = theme
            if let frame = image(IslandSnapshot(settings: model.settings, modules: model.modules, moduleID: "overview",
                                                wallpaper: wallpaper, open: true), size: size, appearance: .darkAqua) {
                frames.append((frame, 1.2))
            }
        }
        model.settings.theme = .black
        writeGIF(frames, width: 760, to: dir.appendingPathComponent("themes.gif"))
    }

    private static func render(_ view: some View, size: CGSize, appearance: NSAppearance.Name, to url: URL) {
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = CGRect(origin: .zero, size: size)
        window.contentView = hosting
        window.orderFrontRegardless()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }
}

private struct IslandSnapshot: View {
    let settings: AppSettings
    let modules: ModuleRegistry
    let moduleID: String
    let wallpaper: NSImage?
    let open: Bool
    var island: NotchViewModel? = nil
    var activity: LiveActivity? = nil
    @State private var selected: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = ThemeStyle.resolve(settings.theme, accent: settings.accent, system: scheme)
        let notch = CGSize(width: 185, height: 32)
        let size = open
            ? NotchGeometry.openSize(width: settings.openWidth, height: settings.openHeight, notch: notch)
            : CGSize(width: NotchGeometry.closedSize(notch: notch).width + (activity == nil ? 0 : LiveActivityCenter.wingWidth * 2),
                     height: notch.height)
        let shape = open ? NotchShape.open : NotchShape.closed
        VStack {
            ZStack(alignment: .top) {
                IslandBackground(style: style, shape: shape, isOpen: open, opacity: settings.backgroundOpacity)
                if !open, let activity {
                    HStack(spacing: 0) {
                        activity.leading.frame(width: LiveActivityCenter.wingWidth)
                        Spacer(minLength: notch.width)
                        activity.trailing.frame(width: LiveActivityCenter.wingWidth)
                    }
                    .padding(.horizontal, Tokens.Radius.closedTop)
                    .frame(height: notch.height)
                }
                if open {
                    IslandContent(modules: modules, selectedID: .constant(moduleID),
                                  notchWidth: notch.width, headerHeight: notch.height, island: island)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            .shadow(color: .black.opacity(open ? Tokens.Opacity.shadow : 0), radius: 12, y: 4)
            .environment(\.themeStyle, style)
            .environment(\.colorScheme, open ? style.colorScheme : .dark)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if let wallpaper {
                Image(nsImage: wallpaper).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color.gray
            }
        }
        .clipped()
    }
}

/// Insel zwischen geschlossen (0) und offen (1) – für das Öffnen-GIF.
private struct GrowingIsland: View {
    let settings: AppSettings
    let modules: ModuleRegistry
    let progress: Double
    let wallpaper: NSImage?

    var body: some View {
        let notch = CGSize(width: 185, height: 32)
        let closed = NotchGeometry.closedSize(notch: notch)
        let open = NotchGeometry.openSize(width: settings.openWidth, height: settings.openHeight, notch: notch)
        let p = CGFloat(progress)
        let size = CGSize(width: closed.width + (open.width - closed.width) * p,
                          height: closed.height + (open.height - closed.height) * p)
        let shape = NotchShape(topCornerRadius: 6 + 13 * min(p, 1), bottomCornerRadius: 14 + 10 * min(p, 1))
        let style = ThemeStyle.resolve(settings.theme, accent: settings.accent, system: .dark)
        VStack {
            ZStack(alignment: .top) {
                IslandBackground(style: style, shape: shape, isOpen: true, opacity: 1)
                IslandContent(modules: modules, selectedID: .constant("overview"), notchWidth: notch.width, headerHeight: notch.height)
                    .frame(width: open.width, height: open.height)
                    .opacity(max(0, (progress - 0.55) / 0.45))
                    .scaleEffect(0.97 + 0.03 * min(p, 1), anchor: .top)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            .shadow(color: .black.opacity(0.35 * min(progress, 1)), radius: 12, y: 4)
            .environment(\.themeStyle, style)
            .environment(\.colorScheme, .dark)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if let wallpaper { Image(nsImage: wallpaper).resizable().aspectRatio(contentMode: .fill) } else { Color.gray }
        }
        .clipped()
    }
}
#endif
