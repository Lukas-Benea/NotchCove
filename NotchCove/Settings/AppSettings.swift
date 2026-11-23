import Foundation
import Observation

// MARK: - Auswahl-Typen

enum NotchTheme: String, CaseIterable, Identifiable, Codable {
    case black, chrome, light, glass, automatic
    var id: String { rawValue }

    var title: String {
        switch self {
        case .black: String(localized: "Schwarz")
        case .chrome: String(localized: "Chrome")
        case .light: String(localized: "Hell")
        case .glass: String(localized: "Glas")
        case .automatic: String(localized: "Automatisch")
        }
    }
}

enum AccentChoice: String, CaseIterable, Identifiable, Codable {
    case system, blue, purple, pink, red, orange, yellow, green, graphite
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .blue: String(localized: "Blau")
        case .purple: String(localized: "Lila")
        case .pink: String(localized: "Rosa")
        case .red: String(localized: "Rot")
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Gelb")
        case .green: String(localized: "Grün")
        case .graphite: String(localized: "Graphit")
        }
    }
}

enum AnimationStyle: String, CaseIterable, Identifiable, Codable {
    case spring, smooth, snappy
    var id: String { rawValue }

    var title: String {
        switch self {
        case .spring: String(localized: "Federnd")
        case .smooth: String(localized: "Sanft")
        case .snappy: String(localized: "Schnell")
        }
    }
}

enum DisplayMode: String, CaseIterable, Identifiable, Codable {
    case main, all, mouse, specific
    var id: String { rawValue }

    var title: String {
        switch self {
        case .main: String(localized: "Hauptbildschirm")
        case .all: String(localized: "Alle Bildschirme")
        case .mouse: String(localized: "Bildschirm mit Mauszeiger")
        case .specific: String(localized: "Bestimmter Bildschirm")
        }
    }
}

enum FloatingPosition: String, CaseIterable, Identifiable, Codable {
    case center, left, right
    var id: String { rawValue }

    var title: String {
        switch self {
        case .center: String(localized: "Mitte")
        case .left: String(localized: "Links")
        case .right: String(localized: "Rechts")
        }
    }
}

enum OpenTrigger: String, CaseIterable, Identifiable, Codable {
    case hover, click
    var id: String { rawValue }

    var title: String {
        switch self {
        case .hover: String(localized: "Beim Darüberfahren")
        case .click: String(localized: "Beim Klicken")
        }
    }
}

enum ClipboardAgeLimit: String, CaseIterable, Identifiable, Codable {
    case never, oneDay, sevenDays, thirtyDays, ninetyDays
    var id: String { rawValue }

    var title: String {
        switch self {
        case .never: String(localized: "Nie")
        case .oneDay: String(localized: "Nach 1 Tag")
        case .sevenDays: String(localized: "Nach 7 Tagen")
        case .thirtyDays: String(localized: "Nach 30 Tagen")
        case .ninetyDays: String(localized: "Nach 90 Tagen")
        }
    }

    var interval: TimeInterval? {
        switch self {
        case .never: nil
        case .oneDay: 86_400
        case .sevenDays: 7 * 86_400
        case .thirtyDays: 30 * 86_400
        case .ninetyDays: 90 * 86_400
        }
    }
}

enum VaultAutoLock: String, CaseIterable, Identifiable, Codable {
    case onClose, oneMinute, fiveMinutes, fifteenMinutes, thirtyMinutes
    var id: String { rawValue }

    var title: String {
        switch self {
        case .onClose: String(localized: "Beim Schließen der Insel")
        case .oneMinute: String(localized: "Nach 1 Minute")
        case .fiveMinutes: String(localized: "Nach 5 Minuten")
        case .fifteenMinutes: String(localized: "Nach 15 Minuten")
        case .thirtyMinutes: String(localized: "Nach 30 Minuten")
        }
    }

    var interval: TimeInterval? {
        switch self {
        case .onClose: nil
        case .oneMinute: 60
        case .fiveMinutes: 300
        case .fifteenMinutes: 900
        case .thirtyMinutes: 1800
        }
    }
}

enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case system, german, english
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "Systemsprache")
        case .german: String(localized: "Deutsch")
        case .english: String(localized: "English")
        }
    }
}

// MARK: - Einstellungen

/// Alle Einstellungen an einer Stelle. Beobachtbar für SwiftUI und Code,
/// gespeichert in `UserDefaults`.
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    // Allgemein
    var showMenuBarIcon: Bool { didSet { save(showMenuBarIcon, .showMenuBarIcon) } }
    var language: AppLanguage {
        didSet {
            save(language, .language)
            AppLanguageSupport.apply(language)
        }
    }

    // Darstellung
    var theme: NotchTheme { didSet { save(theme, .theme) } }
    var accent: AccentChoice { didSet { save(accent, .accent) } }
    var backgroundOpacity: Double { didSet { save(backgroundOpacity, .backgroundOpacity) } }
    var openWidth: Double { didSet { save(openWidth, .openWidth) } }
    var openHeight: Double { didSet { save(openHeight, .openHeight) } }
    var animationStyle: AnimationStyle { didSet { save(animationStyle, .animationStyle) } }

    // Bildschirme & Position
    var displayMode: DisplayMode { didSet { save(displayMode, .displayMode) } }
    var specificScreenID: String { didSet { save(specificScreenID, .specificScreenID) } }
    var floatingPosition: FloatingPosition { didSet { save(floatingPosition, .floatingPosition) } }

    // Hover & Gesten
    var openTrigger: OpenTrigger { didSet { save(openTrigger, .openTrigger) } }
    var hoverDelay: Double { didSet { save(hoverDelay, .hoverDelay) } }
    var hapticsEnabled: Bool { didSet { save(hapticsEnabled, .hapticsEnabled) } }
    var gesturesEnabled: Bool { didSet { save(gesturesEnabled, .gesturesEnabled) } }

    // Datenschutz
    var hideFromScreenCapture: Bool { didSet { save(hideFromScreenCapture, .hideFromScreenCapture) } }

    // Ablage & Drop-Zonen
    var shelfCleanup: ShelfCleanupPolicy { didSet { save(shelfCleanup, .shelfCleanup) } }
    var shelfRemoveAfterDragOut: Bool { didSet { save(shelfRemoveAfterDragOut, .shelfRemoveAfterDragOut) } }
    /// Reihenfolge und An/Aus der Drop-Zonen (gleiche Logik wie bei den Modulen)
    var dropZoneLayout: ModuleLayout {
        didSet { defaults.set(try? JSONEncoder().encode(dropZoneLayout), forKey: Key.dropZoneLayout.rawValue) }
    }

    // Zwischenablage
    var clipboardMaxEntries: Int { didSet { save(clipboardMaxEntries, .clipboardMaxEntries) } }
    var clipboardMaxAge: ClipboardAgeLimit { didSet { save(clipboardMaxAge, .clipboardMaxAge) } }
    /// Privat-Modus: Aufnahme pausiert
    var clipboardPaused: Bool { didSet { save(clipboardPaused, .clipboardPaused) } }
    var clipboardExcludedApps: [String] { didSet { save(clipboardExcludedApps, .clipboardExcludedApps) } }
    var importScreenshots: Bool { didSet { save(importScreenshots, .importScreenshots) } }
    var pasteStackEnabled: Bool { didSet { save(pasteStackEnabled, .pasteStackEnabled) } }

    static let clipboardEntryChoices = [100, 250, 500, 1000, 2500, 5000]

    // Drop-Aktionen
    var dropActionPresentation: DropActionPresentation { didSet { save(dropActionPresentation, .dropActionPresentation) } }
    var dropResultLocation: DropResultLocation { didSet { save(dropResultLocation, .dropResultLocation) } }
    var dropActionLayout: ModuleLayout {
        didSet { defaults.set(try? JSONEncoder().encode(dropActionLayout), forKey: Key.dropActionLayout.rawValue) }
    }
    var jpegQuality: Double { didSet { save(jpegQuality, .jpegQuality) } }
    var resizeMaxEdge: Double { didSet { save(resizeMaxEdge, .resizeMaxEdge) } }
    /// Lieblingsordner für „Kopieren/Verschieben nach …“
    var favoriteFolders: [String] { didSet { save(favoriteFolders, .favoriteFolders) } }

    var enabledDropActions: [DropAction] {
        dropActionLayout.order.compactMap(DropAction.init(rawValue:)).filter { dropActionLayout.isEnabled($0.rawValue) }
    }

    // Phase 5: Module
    var recentColors: [String] { didSet { save(recentColors, .recentColors) } }
    var colorFormatRGB: Bool { didSet { save(colorFormatRGB, .colorFormatRGB) } }
    var bookmarks: [Bookmark] { didSet { saveJSON(bookmarks, .bookmarks) } }
    var dashboardSlots: [DashboardSlot] { didSet { saveJSON(dashboardSlots, .dashboardSlots) } }
    var profiles: [NotchProfile] { didSet { saveJSON(profiles, .profiles) } }
    /// Leer = kein Profil (alle eingeschalteten Module)
    var activeProfileID: String { didSet { save(activeProfileID, .activeProfileID) } }
    var profileAutoSwitch: Bool { didSet { save(profileAutoSwitch, .profileAutoSwitch) } }
    var liveActivitiesEnabled: Bool { didSet { save(liveActivitiesEnabled, .liveActivitiesEnabled) } }
    var downloadActivityEnabled: Bool { didSet { save(downloadActivityEnabled, .downloadActivityEnabled) } }
    var hudEnabled: Bool { didSet { save(hudEnabled, .hudEnabled) } }
    /// Live Activities ausblenden, wenn eine App im Vollbild läuft (Film, Spiel …)
    var hideActivitiesInFullscreen: Bool { didSet { save(hideActivitiesInFullscreen, .hideActivitiesInFullscreen) } }

    var activeProfile: NotchProfile? {
        profiles.first { $0.id.uuidString == activeProfileID }
    }

    private func saveJSON<T: Encodable>(_ value: T, _ key: Key) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key.rawValue)
    }

    var onboardingCompleted: Bool { didSet { save(onboardingCompleted, .onboardingCompleted) } }
    var aiActionsEnabled: Bool { didSet { save(aiActionsEnabled, .aiActionsEnabled) } }
    var minimalMode: Bool { didSet { save(minimalMode, .minimalMode) } }

    // Passwörter (Phase 6)
    var vaultAutoLock: VaultAutoLock { didSet { save(vaultAutoLock, .vaultAutoLock) } }
    var vaultClipboardSeconds: Double { didSet { save(vaultClipboardSeconds, .vaultClipboardSeconds) } }
    var vaultGeneratorEnabled: Bool { didSet { save(vaultGeneratorEnabled, .vaultGeneratorEnabled) } }
    var vaultTOTPEnabled: Bool { didSet { save(vaultTOTPEnabled, .vaultTOTPEnabled) } }
    var vaultCheckEnabled: Bool { didSet { save(vaultCheckEnabled, .vaultCheckEnabled) } }
    var generatorOptions: PasswordGenerator.Options { didSet { saveJSON(generatorOptions, .generatorOptions) } }

    // Window Snap
    var snapEnabled: Bool { didSet { save(snapEnabled, .snapEnabled) } }
    var snapDelay: Double { didSet { save(snapDelay, .snapDelay) } }
    var snapShowPreview: Bool { didSet { save(snapShowPreview, .snapShowPreview) } }
    var snapGap: Double { didSet { save(snapGap, .snapGap) } }
    var customSnapZones: [CustomSnapZone] {
        didSet { defaults.set(try? JSONEncoder().encode(customSnapZones), forKey: Key.customSnapZones.rawValue) }
    }

    /// Eingeschaltete Drop-Zonen in Reihenfolge
    var enabledDropZones: [DropZoneKind] {
        dropZoneLayout.order.compactMap(DropZoneKind.init(rawValue:)).filter { dropZoneLayout.isEnabled($0.rawValue) }
    }

    enum Limits {
        static let openWidth: ClosedRange<Double> = 520...780
        static let openHeight: ClosedRange<Double> = 150...260
        static let backgroundOpacity: ClosedRange<Double> = 0.6...1
        static let hoverDelay: ClosedRange<Double> = 0...0.6
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showMenuBarIcon = defaults.value(.showMenuBarIcon) ?? true
        language = defaults.enumValue(.language) ?? .system
        theme = defaults.enumValue(.theme) ?? .black
        accent = defaults.enumValue(.accent) ?? .system
        backgroundOpacity = (defaults.value(.backgroundOpacity) ?? 1).clamped(to: Limits.backgroundOpacity)
        openWidth = (defaults.value(.openWidth) ?? 640).clamped(to: Limits.openWidth)
        openHeight = (defaults.value(.openHeight) ?? 190).clamped(to: Limits.openHeight)
        animationStyle = defaults.enumValue(.animationStyle) ?? .spring
        displayMode = defaults.enumValue(.displayMode) ?? .main
        specificScreenID = defaults.value(.specificScreenID) ?? ""
        floatingPosition = defaults.enumValue(.floatingPosition) ?? .center
        openTrigger = defaults.enumValue(.openTrigger) ?? .hover
        hoverDelay = (defaults.value(.hoverDelay) ?? 0.15).clamped(to: Limits.hoverDelay)
        hapticsEnabled = defaults.value(.hapticsEnabled) ?? true
        gesturesEnabled = defaults.value(.gesturesEnabled) ?? true
        hideFromScreenCapture = defaults.value(.hideFromScreenCapture) ?? false
        shelfCleanup = defaults.enumValue(.shelfCleanup) ?? .never
        shelfRemoveAfterDragOut = defaults.value(.shelfRemoveAfterDragOut) ?? false
        let storedZones = defaults.data(forKey: Key.dropZoneLayout.rawValue)
            .flatMap { try? JSONDecoder().decode(ModuleLayout.self, from: $0) } ?? ModuleLayout()
        dropZoneLayout = storedZones.normalized(known: DropZoneKind.allCases.map { ($0.rawValue, true) })
        clipboardMaxEntries = (defaults.value(.clipboardMaxEntries) ?? 1000).clamped(to: 10...5000)
        clipboardMaxAge = defaults.enumValue(.clipboardMaxAge) ?? .never
        clipboardPaused = defaults.value(.clipboardPaused) ?? false
        clipboardExcludedApps = defaults.value(.clipboardExcludedApps) ?? ClipboardLogic.defaultExcludedApps
        importScreenshots = defaults.value(.importScreenshots) ?? true
        pasteStackEnabled = defaults.value(.pasteStackEnabled) ?? false
        dropActionPresentation = defaults.enumValue(.dropActionPresentation) ?? .grouped
        dropResultLocation = defaults.enumValue(.dropResultLocation) ?? .besideOriginalAndShelf
        let storedActions = defaults.data(forKey: Key.dropActionLayout.rawValue)
            .flatMap { try? JSONDecoder().decode(ModuleLayout.self, from: $0) } ?? ModuleLayout()
        dropActionLayout = storedActions.normalized(known: DropAction.allCases.map { ($0.rawValue, $0.isEnabledByDefault) })
        jpegQuality = (defaults.value(.jpegQuality) ?? 0.85).clamped(to: 0.3...1)
        resizeMaxEdge = (defaults.value(.resizeMaxEdge) ?? 1920).clamped(to: 320...8000)
        favoriteFolders = defaults.value(.favoriteFolders) ?? [
            FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].path(percentEncoded: false),
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].path(percentEncoded: false),
        ]
        snapEnabled = defaults.value(.snapEnabled) ?? true
        snapDelay = (defaults.value(.snapDelay) ?? 0.35).clamped(to: 0...1)
        snapShowPreview = defaults.value(.snapShowPreview) ?? true
        snapGap = (defaults.value(.snapGap) ?? 0).clamped(to: 0...24)
        customSnapZones = defaults.data(forKey: Key.customSnapZones.rawValue)
            .flatMap { try? JSONDecoder().decode([CustomSnapZone].self, from: $0) } ?? []
        recentColors = defaults.value(.recentColors) ?? []
        colorFormatRGB = defaults.value(.colorFormatRGB) ?? false
        bookmarks = Self.decode([Bookmark].self, defaults, .bookmarks) ?? []
        dashboardSlots = DashboardLogic.fitted(Self.decode([DashboardSlot].self, defaults, .dashboardSlots) ?? DashboardLogic.defaultSlots)
        profiles = Self.decode([NotchProfile].self, defaults, .profiles) ?? NotchProfile.templates
        activeProfileID = defaults.value(.activeProfileID) ?? ""
        profileAutoSwitch = defaults.value(.profileAutoSwitch) ?? false
        liveActivitiesEnabled = defaults.value(.liveActivitiesEnabled) ?? true
        downloadActivityEnabled = defaults.value(.downloadActivityEnabled) ?? false
        hudEnabled = defaults.value(.hudEnabled) ?? false
        hideActivitiesInFullscreen = defaults.value(.hideActivitiesInFullscreen) ?? true
        onboardingCompleted = defaults.value(.onboardingCompleted) ?? false
        aiActionsEnabled = defaults.value(.aiActionsEnabled) ?? true
        minimalMode = defaults.value(.minimalMode) ?? false
        vaultAutoLock = defaults.enumValue(.vaultAutoLock) ?? .fiveMinutes
        vaultClipboardSeconds = (defaults.value(.vaultClipboardSeconds) ?? 30).clamped(to: 10...120)
        vaultGeneratorEnabled = defaults.value(.vaultGeneratorEnabled) ?? true
        vaultTOTPEnabled = defaults.value(.vaultTOTPEnabled) ?? true
        vaultCheckEnabled = defaults.value(.vaultCheckEnabled) ?? true
        generatorOptions = Self.decode(PasswordGenerator.Options.self, defaults, .generatorOptions) ?? .init()
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ defaults: UserDefaults, _ key: Key) -> T? {
        defaults.data(forKey: key.rawValue).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func save<T>(_ value: T, _ key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }

    private func save<T: RawRepresentable>(_ value: T, _ key: Key) where T.RawValue == String {
        defaults.set(value.rawValue, forKey: key.rawValue)
    }

    enum Key: String {
        case showMenuBarIcon, language
        case theme, accent, backgroundOpacity, openWidth, openHeight, animationStyle
        case displayMode, specificScreenID, floatingPosition
        case openTrigger, hoverDelay, hapticsEnabled, gesturesEnabled
        case hideFromScreenCapture
        case moduleLayout
        case shelfCleanup, shelfRemoveAfterDragOut, dropZoneLayout
        case clipboardMaxEntries, clipboardMaxAge, clipboardPaused, clipboardExcludedApps
        case importScreenshots, pasteStackEnabled
        case dropActionPresentation, dropResultLocation, dropActionLayout, jpegQuality, resizeMaxEdge, favoriteFolders
        case snapEnabled, snapDelay, snapShowPreview, snapGap, customSnapZones
        case recentColors, colorFormatRGB, bookmarks, dashboardSlots, profiles, activeProfileID, profileAutoSwitch
        case liveActivitiesEnabled, downloadActivityEnabled, hudEnabled, hideActivitiesInFullscreen
        case onboardingCompleted, aiActionsEnabled, minimalMode
        case vaultAutoLock, vaultClipboardSeconds, vaultGeneratorEnabled, vaultTOTPEnabled, vaultCheckEnabled, generatorOptions
    }
}

extension UserDefaults {
    fileprivate func value<T>(_ key: AppSettings.Key) -> T? {
        object(forKey: key.rawValue) as? T
    }

    fileprivate func enumValue<T: RawRepresentable>(_ key: AppSettings.Key) -> T? where T.RawValue == String {
        string(forKey: key.rawValue).flatMap { T(rawValue: $0) }
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
