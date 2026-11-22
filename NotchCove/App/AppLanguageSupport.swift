import AppKit

/// Sprache der App: System, Deutsch oder Englisch (wirkt nach einem Neustart).
enum AppLanguageSupport {
    /// Sprache, mit der die App gestartet wurde
    static let launchLanguage: AppLanguage = AppModel.shared.settings.language

    /// Beim Start setzen, bevor Texte geladen werden.
    static func apply(_ language: AppLanguage) {
        switch language {
        case .system: UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        case .german: UserDefaults.standard.set(["de"], forKey: "AppleLanguages")
        case .english: UserDefaults.standard.set(["en"], forKey: "AppleLanguages")
        }
    }

    static func relaunch() {
        apply(AppModel.shared.settings.language)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }
}
