import SwiftUI

/// Welche Seite der Einstellungen offen ist (auch von außen setzbar).
@Observable
final class SettingsRouter {
    var page: SettingsPage?
    init(page: SettingsPage = .general) { self.page = page }
}

enum SettingsPage: String, CaseIterable, Identifiable, Hashable {
    case general, appearance, screens, hover, modules, dashboard, profiles
    case shelf, dropActions, clipboard, windowSnap, passwords, shortcuts, privacy, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "Allgemein")
        case .appearance: String(localized: "Darstellung")
        case .screens: String(localized: "Bildschirme & Position")
        case .hover: String(localized: "Hover & Gesten")
        case .modules: String(localized: "Module")
        case .dashboard: String(localized: "Dashboard")
        case .profiles: String(localized: "Profile")
        case .shelf: String(localized: "Ablage")
        case .dropActions: "Drop-Aktionen"
        case .clipboard: String(localized: "Zwischenablage")
        case .windowSnap: String(localized: "Window Snap")
        case .passwords: String(localized: "Passwörter")
        case .shortcuts: String(localized: "Tastenkürzel")
        case .privacy: String(localized: "Datenschutz")
        case .about: String(localized: "Über")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintbrush"
        case .screens: "display.2"
        case .hover: "cursorarrow.motionlines"
        case .modules: "square.stack.3d.up"
        case .dashboard: "square.grid.2x2"
        case .profiles: "person.crop.circle"
        case .shelf: "tray"
        case .dropActions: "arrow.down.doc"
        case .clipboard: "clipboard"
        case .windowSnap: "rectangle.split.2x1"
        case .passwords: "key"
        case .shortcuts: "command"
        case .privacy: "hand.raised"
        case .about: "info.circle"
        }
    }

    static let sections: [(title: String?, pages: [SettingsPage])] = [
        (nil, [.general, .appearance, .screens, .hover]),
        (String(localized: "Funktionen"), [.modules, .dashboard, .profiles, .shelf, .dropActions, .clipboard, .windowSnap, .passwords]),
        (String(localized: "System"), [.shortcuts, .privacy, .about]),
    ]
}

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let modules: ModuleRegistry
    @Bindable var router: SettingsRouter

    init(settings: AppSettings, modules: ModuleRegistry, router: SettingsRouter = SettingsRouter()) {
        self.settings = settings
        self.modules = modules
        self.router = router
    }

    init(settings: AppSettings, modules: ModuleRegistry, initialPage: SettingsPage) {
        self.init(settings: settings, modules: modules, router: SettingsRouter(page: initialPage))
    }

    private var selection: SettingsPage? { router.page }

    var body: some View {
        NavigationSplitView {
            List(selection: $router.page) {
                ForEach(SettingsPage.sections, id: \.pages) { section in
                    Section {
                        ForEach(section.pages) { page in
                            Label(page.title, systemImage: page.symbol)
                                .tag(page)
                        }
                    } header: {
                        if let title = section.title { Text(title) }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            detail(for: selection ?? .general)
                .navigationTitle((selection ?? .general).title)
        }
        .tint(settings.accent.color)
    }

    @ViewBuilder
    private func detail(for page: SettingsPage) -> some View {
        switch page {
        case .general: GeneralSettingsPage(settings: settings)
        case .appearance: AppearanceSettingsPage(settings: settings, modules: modules)
        case .screens: ScreenSettingsPage(settings: settings)
        case .hover: HoverSettingsPage(settings: settings)
        case .modules: ModuleSettingsPage(modules: modules, settings: settings)
        case .privacy: PrivacySettingsPage(settings: settings)
        case .about: AboutSettingsPage()
        case .dashboard: DashboardSettingsPage(settings: settings)
        case .profiles: ProfileSettingsPage(settings: settings, modules: modules)
        case .shelf: ShelfSettingsPage(settings: settings, shelf: AppModel.shared.shelf)
        case .dropActions: DropZoneSettingsPage(settings: settings)
        case .clipboard: ClipboardSettingsPage(settings: settings, store: AppModel.shared.clipboard)
        case .windowSnap: WindowSnapSettingsPage(settings: settings)
        case .passwords: PasswordSettingsPage(settings: settings, vault: AppModel.shared.vault)
        case .shortcuts: ShortcutSettingsPage()
        }
    }
}
