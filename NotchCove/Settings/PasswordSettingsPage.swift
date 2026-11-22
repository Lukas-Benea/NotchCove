import LocalAuthentication
import SwiftUI

struct PasswordSettingsPage: View {
    @Bindable var settings: AppSettings
    let vault: VaultStore

    private var biometryName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType == .touchID ? String(localized: "Touch ID") : "Mac-Passwort"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Entsperren mit", value: biometryName)
                Picker("Automatisch sperren", selection: $settings.vaultAutoLock) {
                    ForEach(VaultAutoLock.allCases) { Text($0.title).tag($0) }
                }
                Picker("Zwischenablage leeren nach", selection: $settings.vaultClipboardSeconds) {
                    ForEach([15.0, 30, 60, 90], id: \.self) { Text("\(Int($0)) Sekunden").tag($0) }
                }
                Button("Tresor jetzt sperren") { vault.lock() }
                    .disabled(vault.isLocked)
            } header: {
                Text("Sicherheit")
            } footer: {
                Text("Einträge liegen verschlüsselt im Schlüsselbund dieses Macs und verlassen ihn nie. Der Tresor sperrt sich außerdem immer beim Ruhezustand und bei der Bildschirmsperre. Kopierte Passwörter sind als vertraulich markiert – sie landen nicht im Verlauf der Zwischenablage.")
            }

            Section {
                Toggle("Passwort-Generator", isOn: $settings.vaultGeneratorEnabled)
                Toggle("2FA-Codes (TOTP)", isOn: $settings.vaultTOTPEnabled)
                Toggle("Passwort-Check (schwach, mehrfach verwendet)", isOn: $settings.vaultCheckEnabled)
            } header: {
                Text("Funktionen")
            } footer: {
                Text("Der Check läuft lokal und vergleicht nur mit einer kleinen Liste häufiger Passwörter – ohne Internet.")
            }

            Section("Tastatur im Passwort-Tab") {
                LabeledContent("Eintrag wählen", value: "↑ ↓")
                LabeledContent("Passwort kopieren", value: "↩ oder ⌘C")
                LabeledContent("Benutzername kopieren", value: "⇧⌘C")
            }
        }
        .formStyle(.grouped)
    }
}
