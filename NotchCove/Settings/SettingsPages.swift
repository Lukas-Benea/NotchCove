import ServiceManagement
import SwiftUI

// MARK: - Allgemein

struct GeneralSettingsPage: View {
    @Bindable var settings: AppSettings
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var languageAtLaunch = AppLanguageSupport.launchLanguage

    var body: some View {
        Form {
            Section {
                Toggle("Beim Anmelden starten", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let loginError {
                    Text(loginError)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle("Symbol in der Menüleiste", isOn: $settings.showMenuBarIcon)
            } footer: {
                if !settings.showMenuBarIcon {
                    Text("Die Einstellungen öffnest du dann über die Insel oder indem du \(AppInfo.name) erneut startest.")
                }
            }

            Section {
                Picker("Sprache", selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                }
                if settings.language != languageAtLaunch {
                    Button("\(AppInfo.name) neu starten") { AppLanguageSupport.relaunch() }
                }
            } footer: {
                Text("Die Sprache ändert sich nach einem Neustart von NotchCove.")
            }
        }
        .formStyle(.grouped)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = String(localized: "Konnte nicht geändert werden: \(error.localizedDescription)")
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

// MARK: - Darstellung

struct AppearanceSettingsPage: View {
    @Bindable var settings: AppSettings
    let modules: ModuleRegistry

    var body: some View {
        Form {
            Section {
                ThemePreview(settings: settings, modules: modules)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                LabeledContent("Theme") {
                    HStack(spacing: Tokens.Spacing.s) {
                        ForEach(NotchTheme.allCases) { theme in
                            ThemeSwatch(theme: theme, isSelected: settings.theme == theme) {
                                settings.theme = theme
                            }
                        }
                    }
                }
                LabeledContent("Akzentfarbe") {
                    HStack(spacing: Tokens.Spacing.xs) {
                        ForEach(AccentChoice.allCases) { accent in
                            AccentSwatch(accent: accent, isSelected: settings.accent == accent) {
                                settings.accent = accent
                            }
                        }
                    }
                }
            } footer: {
                Text("Geschlossen bleibt die Insel immer schwarz, damit sie mit der echten Notch verschmilzt.")
            }

            Section {
                Slider(value: $settings.backgroundOpacity, in: AppSettings.Limits.backgroundOpacity) {
                    Text("Deckkraft")
                } minimumValueLabel: { Text("") } maximumValueLabel: {
                    Text(settings.backgroundOpacity, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                Slider(value: $settings.openWidth, in: AppSettings.Limits.openWidth) {
                    Text("Breite")
                } minimumValueLabel: { Text("") } maximumValueLabel: {
                    Text(verbatim: "\(Int(settings.openWidth)) pt").monospacedDigit()
                }
                Slider(value: $settings.openHeight, in: AppSettings.Limits.openHeight) {
                    Text("Höhe")
                } minimumValueLabel: { Text("") } maximumValueLabel: {
                    Text(verbatim: "\(Int(settings.openHeight)) pt").monospacedDigit()
                }
                Toggle("Minimal-Modus", isOn: $settings.minimalMode)
                    .help("Nur der Name des Moduls statt aller Tabs; Wechsel per Zwei-Finger-Wisch")
                Picker("Animation", selection: $settings.animationStyle) {
                    ForEach(AnimationStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("„Bewegung reduzieren“ aus den Bedienungshilfen wird immer berücksichtigt.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct ThemeSwatch: View {
    let theme: NotchTheme
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = ThemeStyle.resolve(theme, accent: .system, system: scheme)
        Button(action: action) {
            VStack(spacing: Tokens.Spacing.xxs) {
                IslandBackground(style: style, shape: NotchShape.open, isOpen: true, opacity: 1)
                    .frame(width: 52, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.15),
                                          lineWidth: isSelected ? 2 : 0.5)
                    }
                Text(theme.title)
                    .font(.caption)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Theme \(theme.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct AccentSwatch: View {
    let accent: AccentChoice
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(accent == .system
                      ? AnyShapeStyle(AngularGradient(colors: [.red, .yellow, .green, .blue, .purple, .red], center: .center))
                      : AnyShapeStyle(accent.swatch))
                .frame(width: 16, height: 16)
                .overlay {
                    if isSelected {
                        Circle().fill(.white).frame(width: 6, height: 6)
                    }
                }
                .overlay { Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5) }
        }
        .buttonStyle(.plain)
        .help(accent.title)
        .accessibilityLabel("Akzentfarbe \(accent.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Bildschirme & Position

struct ScreenSettingsPage: View {
    @Bindable var settings: AppSettings
    @State private var screens: [(id: String, name: String, hasNotch: Bool)] = []

    var body: some View {
        Form {
            Section {
                Picker("Insel anzeigen auf", selection: $settings.displayMode) {
                    ForEach(DisplayMode.allCases) { Text($0.title).tag($0) }
                }
                if settings.displayMode == .specific {
                    Picker("Bildschirm", selection: $settings.specificScreenID) {
                        ForEach(screens, id: \.id) { screen in
                            Text(screen.name).tag(screen.id)
                        }
                    }
                }
            }

            Section {
                Picker("Position", selection: $settings.floatingPosition) {
                    ForEach(FloatingPosition.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Gilt für Bildschirme ohne Notch. Dort schwebt die Insel als simulierte Notch am oberen Rand.")
            }

            Section("Erkannte Bildschirme") {
                ForEach(screens, id: \.id) { screen in
                    LabeledContent(screen.name) {
                        Text(screen.hasNotch ? String(localized: "Mit Notch") : String(localized: "Ohne Notch"))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: reloadScreens)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            reloadScreens()
        }
    }

    private func reloadScreens() {
        screens = NSScreen.screens.map {
            ($0.uuidString, $0.localizedName, NotchGeometry.notch(for: $0.metrics).isPhysical)
        }
        if settings.specificScreenID.isEmpty, let first = screens.first {
            settings.specificScreenID = first.id
        }
    }
}

// MARK: - Hover & Gesten

struct HoverSettingsPage: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Picker("Insel öffnen", selection: $settings.openTrigger) {
                    ForEach(OpenTrigger.allCases) { Text($0.title).tag($0) }
                }
                if settings.openTrigger == .hover {
                    Slider(value: $settings.hoverDelay, in: AppSettings.Limits.hoverDelay) {
                        Text("Verzögerung")
                    } minimumValueLabel: { Text("") } maximumValueLabel: {
                        Text(settings.hoverDelay, format: .number.precision(.fractionLength(2)))
                            .monospacedDigit()
                    }
                }
            } footer: {
                Text("Eine kurze Verzögerung verhindert, dass die Insel beim Vorbeifahren aufspringt.")
            }

            Section {
                Toggle("Haptisches Feedback", isOn: $settings.hapticsEnabled)
                Toggle("Trackpad-Gesten", isOn: $settings.gesturesEnabled)
            } footer: {
                Text("Mit zwei Fingern über der Notch nach unten wischen öffnet die Insel, nach oben schließt sie.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Module

struct ModuleSettingsPage: View {
    let modules: ModuleRegistry
    let settings: AppSettings

    var body: some View {
        Form {
            Section {
                List {
                    ForEach(modules.ordered, id: \.id) { module in
                        HStack(spacing: Tokens.Spacing.s) {
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(.tertiary)
                            Image(systemName: module.icon)
                                .frame(width: 20)
                                .foregroundStyle(.secondary)
                            Text(module.title)
                            Spacer()
                            Toggle(module.title, isOn: Binding(
                                get: { modules.isEnabled(module.id) },
                                set: { modules.setEnabled($0, for: module.id) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                        .padding(.vertical, Tokens.Spacing.xxs)
                    }
                    .onMove { modules.move(fromOffsets: $0, toOffset: $1) }
                }
                .frame(minHeight: CGFloat(modules.ordered.count) * 36)
                .scrollDisabled(true)
            } header: {
                Text("Reihenfolge und Sichtbarkeit")
            } footer: {
                Text("Zum Umsortieren ziehen. Ausgeschaltete Module verbrauchen keine Ressourcen. Was links und rechts der Notch keinen Platz hat, steht im „…“-Menü.")
            }
            ClosedNotchSettingsSection(settings: settings)
        }
        .formStyle(.grouped)
    }
}

// MARK: - Datenschutz

struct PrivacySettingsPage: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("In Bildschirmfotos und Aufnahmen ausblenden", isOn: $settings.hideFromScreenCapture)
            } footer: {
                Text("Die Insel ist dann auf Screenshots, Bildschirmaufnahmen und beim Teilen des Bildschirms unsichtbar.")
            }
            Section {
                Label("Keine Daten verlassen deinen Mac.", systemImage: "lock")
                Label("Keine Analysen, kein Tracking.", systemImage: "eye.slash")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Über

struct AboutSettingsPage: View {
    var body: some View {
        VStack(spacing: Tokens.Spacing.s) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text(AppInfo.name)
                .font(.title2.weight(.semibold))
            Text("Version \(AppInfo.version) (\(AppInfo.build))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Einführung erneut zeigen") { OnboardingWindowController.shared.show() }
                .padding(.top, Tokens.Spacing.s)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
