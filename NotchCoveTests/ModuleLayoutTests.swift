import Foundation
import Testing
@testable import NotchCove

struct ModuleLayoutTests {
    let known: [(id: String, enabledByDefault: Bool)] = [
        ("overview", true), ("shelf", true), ("clipboard", false),
    ]

    @Test func freshLayoutUsesCatalogOrderAndDefaults() {
        let layout = ModuleLayout().normalized(known: known)
        #expect(layout.order == ["overview", "shelf", "clipboard"])
        #expect(layout.isEnabled("overview"))
        #expect(!layout.isEnabled("clipboard"))
    }

    @Test func normalizeDropsUnknownAndDuplicates() {
        let stored = ModuleLayout(order: ["shelf", "gone", "shelf", "overview"], disabled: ["gone", "overview"])
        let layout = stored.normalized(known: known)
        #expect(layout.order == ["shelf", "overview", "clipboard"])
        #expect(layout.disabled == ["overview", "clipboard"])
    }

    @Test func normalizeKeepsUserChoiceForKnownModules() {
        // Nutzer hat clipboard eingeschaltet – darf nicht wieder auf den Standard fallen
        let stored = ModuleLayout(order: ["overview", "shelf", "clipboard"], disabled: [])
        #expect(stored.normalized(known: known).isEnabled("clipboard"))
    }

    @Test func moveDownAndUp() {
        var layout = ModuleLayout(order: ["a", "b", "c", "d"])
        layout.move(fromOffsets: [0], toOffset: 3)
        #expect(layout.order == ["b", "c", "a", "d"])
        layout.move(fromOffsets: [3], toOffset: 0)
        #expect(layout.order == ["d", "b", "c", "a"])
        layout.move(fromOffsets: [0, 1], toOffset: 4)
        #expect(layout.order == ["c", "a", "d", "b"])
    }

    @Test func toggleEnabled() {
        var layout = ModuleLayout(order: ["a"])
        layout.setEnabled(false, for: "a")
        #expect(!layout.isEnabled("a"))
        layout.setEnabled(true, for: "a")
        #expect(layout.isEnabled("a"))
    }

    @Test func roundTripsThroughJSON() throws {
        let layout = ModuleLayout(order: ["a", "b"], disabled: ["b"])
        let data = try JSONEncoder().encode(layout)
        #expect(try JSONDecoder().decode(ModuleLayout.self, from: data) == layout)
    }
}

struct AppSettingsTests {
    @Test func clampsStoredValues() throws {
        let defaults = try #require(UserDefaults(suiteName: "NotchCoveTests-\(UUID().uuidString)"))
        defaults.set(5000.0, forKey: AppSettings.Key.openWidth.rawValue)
        defaults.set("unbekannt", forKey: AppSettings.Key.theme.rawValue)
        let settings = AppSettings(defaults: defaults)
        #expect(settings.openWidth == AppSettings.Limits.openWidth.upperBound)
        #expect(settings.theme == .black)
    }

    @Test func persistsChanges() throws {
        let suite = "NotchCoveTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        AppSettings(defaults: defaults).theme = .chrome
        #expect(AppSettings(defaults: defaults).theme == .chrome)
    }

    @Test func automaticThemeFollowsSystem() {
        #expect(ThemeStyle.resolve(.automatic, accent: .system, system: .dark).surface == .black)
        #expect(ThemeStyle.resolve(.automatic, accent: .system, system: .light).surface == .light)
        #expect(ThemeStyle.resolve(.chrome, accent: .system, system: .light).colorScheme == .dark)
    }
}
