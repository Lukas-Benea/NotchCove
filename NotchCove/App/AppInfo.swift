import Foundation

/// Zentrale Stelle für Name und Kennung der App.
/// Die Werte kommen aus `Config/NotchCove.xcconfig` (APP_NAME, APP_BUNDLE_ID).
enum AppInfo {
    static let name: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
        ?? "NotchCove"

    static let bundleID: String = Bundle.main.bundleIdentifier ?? "com.lukasbenea.notchcove"

    static let version: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"

    static let build: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"

    /// `~/Library/Application Support/<App-Name>/`
    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(name, isDirectory: true)
    }

    /// Läuft gerade ein Unit-Test-Host? Dann keine Fenster/Monitore starten.
    static let isRunningTests: Bool =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || NSClassFromString("XCTestCase") != nil
}
