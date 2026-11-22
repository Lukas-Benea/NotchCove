import KeyboardShortcuts
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Zwischenablage

struct ClipboardSettingsPage: View {
    @Bindable var settings: AppSettings
    let store: ClipboardStore
    @State private var accessibilityGranted = AccessibilityPermission.isGranted
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section {
                Toggle("Privat-Modus (Aufnahme pausieren)", isOn: $settings.clipboardPaused)
                Picker("Höchstens", selection: $settings.clipboardMaxEntries) {
                    ForEach(AppSettings.clipboardEntryChoices, id: \.self) { count in
                        Text("\(count.formatted()) Einträge").tag(count)
                    }
                }
                Picker("Einträge entfernen", selection: $settings.clipboardMaxAge) {
                    ForEach(ClipboardAgeLimit.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Neue Bildschirmfotos übernehmen", isOn: $settings.importScreenshots)
            } header: {
                Text("Verlauf")
            } footer: {
                Text("Gepinnte Einträge und Snippets zählen nicht mit und werden nie automatisch entfernt. Bildschirmfotos landen zusätzlich in der Ablage. Aktuell \(store.entries.count.formatted()) Einträge.")
            }

            Section {
                LabeledContent("Passwörter") {
                    Label("Werden nie gespeichert", systemImage: "lock.fill")
                        .foregroundStyle(.secondary)
                }
                ExcludedAppsList(settings: settings)
            } header: {
                Text("Datenschutz")
            } footer: {
                Text("Inhalte, die Passwort-Manager als vertraulich markieren (1Password, Bitwarden, Schlüsselbund …), werden immer übersprungen – auch ohne Eintrag in der Liste.")
            }

            Section {
                LabeledContent("Direkt einfügen") {
                    if accessibilityGranted {
                        Label("Erlaubt", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Recht erteilen …") { AccessibilityPermission.request() }
                    }
                }
            } header: {
                Text("Einfügen")
            } footer: {
                Text("Klick = kopieren · ⌘-Klick oder ↩ = in die vorherige App einfügen · ⌥ = als reiner Text · ⌘1–9 = Eintrag 1–9 einfügen · ⇧⌘P = pinnen. Direktes Einfügen braucht das Recht „Bedienungshilfen“.")
            }

            Section {
                Toggle("Apple Intelligence (Umformulieren, Zusammenfassen, Korrigieren, Übersetzen)", isOn: $settings.aiActionsEnabled)
                    .disabled(!LocalAI.isAvailable)
            } header: {
                Text("Lokale KI")
            } footer: {
                Text(LocalAI.isAvailable
                     ? String(localized: "Rechtsklick auf einen Text-Eintrag → Apple Intelligence. Läuft vollständig auf diesem Mac, ohne Cloud.")
                     : String(localized: "Apple Intelligence ist auf diesem Mac nicht aktiv. Sobald es aktiviert ist, erscheinen die Funktionen automatisch."))
            }

            Section {
                Button("Alles außer Gepinntem löschen …", role: .destructive) { confirmClear = true }
                    .disabled(store.entries.allSatisfy(\.isPinned))
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibilityGranted = AccessibilityPermission.isGranted
        }
        .confirmationDialog("Verlauf löschen? Gepinnte Einträge und Snippets bleiben erhalten.", isPresented: $confirmClear) {
            Button("Löschen", role: .destructive) { store.deleteAllUnpinned() }
        }
    }
}

private struct ExcludedAppsList: View {
    @Bindable var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
            HStack {
                Text("Ausgeschlossene Apps")
                Spacer()
                Button("Hinzufügen …", action: addApp)
            }
            if settings.clipboardExcludedApps.isEmpty {
                Text("Keine")
                    .foregroundStyle(.secondary)
            }
            ForEach(settings.clipboardExcludedApps, id: \.self) { bundleID in
                HStack(spacing: Tokens.Spacing.xs) {
                    let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
                    Image(nsImage: url.map { NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false)) }
                          ?? NSWorkspace.shared.icon(for: .application))
                        .resizable()
                        .frame(width: 20, height: 20)
                    Text(url.map { FileManager.default.displayName(atPath: $0.path(percentEncoded: false)) } ?? bundleID)
                    Spacer()
                    Button {
                        settings.clipboardExcludedApps.removeAll { $0 == bundleID }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Entfernen")
                }
            }
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Ausschließen")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !settings.clipboardExcludedApps.contains(id) {
                settings.clipboardExcludedApps.append(id)
            }
        }
    }
}

// MARK: - Tastenkürzel

struct ShortcutSettingsPage: View {
    var body: some View {
        Form {
            Section {
                KeyboardShortcuts.Recorder("Zwischenablage öffnen", name: .openClipboard)
                KeyboardShortcuts.Recorder("Insel öffnen/schließen", name: .toggleIsland)
                KeyboardShortcuts.Recorder("Privat-Modus umschalten", name: .togglePrivateMode)
                KeyboardShortcuts.Recorder("Nächstes vom Paste-Stapel einfügen", name: .pasteNextFromStack)
            } header: {
                Text("Global")
            } footer: {
                Text("Funktionieren in jeder App. Die Kürzel für Window Snap findest du unter „Window Snap“.")
            }

            Section("In der Insel") {
                LabeledContent("Eintrag 1–9 einfügen", value: "⌘1 … ⌘9")
                LabeledContent("Pinnen", value: "⇧⌘P")
                LabeledContent("Einfügen / nur kopieren", value: "↩ / ⌘↩")
                LabeledContent("Als reiner Text", value: "⌥")
                LabeledContent("Löschen", value: "⌘⌫")
                LabeledContent("Vorschau (Ablage)", value: "Leertaste")
                LabeledContent("Schließen", value: "esc")
            }
        }
        .formStyle(.grouped)
    }
}
