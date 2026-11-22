import SwiftUI

@main
struct NotchCoveApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra(isInserted: Binding(
            get: { model.settings.showMenuBarIcon },
            set: { model.settings.showMenuBarIcon = $0 }
        )) {
            MenuBarMenu()
        } label: {
            Image(systemName: "rectangle.topthird.inset.filled")
                .accessibilityLabel(AppInfo.name)
        }
        .menuBarExtraStyle(.menu)
    }
}

private struct MenuBarMenu: View {
    @State private var model = AppModel.shared

    var body: some View {
        Menu("Profil") {
            Picker("Profil", selection: Binding(
                get: { model.settings.activeProfileID },
                set: { id in model.profileManager.select(model.settings.profiles.first { $0.id.uuidString == id }) }
            )) {
                Text("Kein Profil").tag("")
                ForEach(model.settings.profiles) { Text($0.name).tag($0.id.uuidString) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        Divider()
        Button("Einstellungen …") {
            SettingsWindowController.shared.show()
        }
        .keyboardShortcut(",")

        Divider()

        Button("\(AppInfo.name) beenden") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !AppInfo.isRunningTests else { return }
        NSApp.setActivationPolicy(.accessory)
        AppModel.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.nowPlaying.stop()
    }

    /// Erneutes Öffnen der App (z. B. aus dem Finder) zeigt die Einstellungen –
    /// wichtig, falls das Menüleisten-Symbol ausgeblendet ist.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return true
    }
}
