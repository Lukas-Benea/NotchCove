import SwiftUI

// MARK: - Dashboard

struct DashboardSettingsPage: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section {
                ForEach($settings.dashboardSlots) { $slot in
                    HStack {
                        Picker("Widget", selection: $slot.widget) {
                            ForEach(DashboardWidget.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                        }
                        Picker("Größe", selection: $slot.span) {
                            Text("Klein").tag(1)
                            Text("Breit").tag(2)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 140)
                        .labelsHidden()
                        Button {
                            settings.dashboardSlots.removeAll { $0.id == slot.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Widget entfernen")
                    }
                }
                .onMove { settings.dashboardSlots.move(fromOffsets: $0, toOffset: $1) }

                Button("Widget hinzufügen") {
                    settings.dashboardSlots.append(DashboardSlot(widget: .battery, span: 1))
                }
                .disabled(DashboardLogic.usedUnits(settings.dashboardSlots) >= DashboardLogic.capacity)
            } header: {
                Text("Widgets der Übersicht")
            } footer: {
                Text("Vier Plätze: „Breit“ belegt zwei. Belegt: \(DashboardLogic.usedUnits(settings.dashboardSlots)) von \(DashboardLogic.capacity). Was nicht passt, wird ausgeblendet.")
            }
            Section {
                Button("Standard wiederherstellen") { settings.dashboardSlots = DashboardLogic.defaultSlots }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Profile

struct ProfileSettingsPage: View {
    @Bindable var settings: AppSettings
    let modules: ModuleRegistry
    @State private var editingID: UUID?

    private let weekdayNames = [(2, String(localized: "Mo")), (3, String(localized: "Di")), (4, String(localized: "Mi")), (5, String(localized: "Do")), (6, String(localized: "Fr")), (7, String(localized: "Sa")), (1, String(localized: "So"))]

    var body: some View {
        Form {
            Section {
                Picker("Aktives Profil", selection: Binding(
                    get: { settings.activeProfileID },
                    set: { id in AppModel.shared.profileManager.select(settings.profiles.first { $0.id.uuidString == id }) }
                )) {
                    Text("Kein Profil (alle Module)").tag("")
                    ForEach(settings.profiles) { Label($0.name, systemImage: $0.symbol).tag($0.id.uuidString) }
                }
                Toggle("Automatisch nach Zeitplan wechseln", isOn: $settings.profileAutoSwitch)
            } footer: {
                Text("Ein Profil bestimmt, welche Module in der Insel als Tabs erscheinen. Manuelles Wählen schaltet die Automatik aus.")
            }

            ForEach($settings.profiles) { $profile in
                Section {
                    DisclosureGroup(isExpanded: Binding(get: { editingID == profile.id },
                                                        set: { editingID = $0 ? profile.id : nil })) {
                        TextField("Name", text: $profile.name)
                        Text("Module")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(modules.ordered, id: \.id) { module in
                            Toggle(isOn: Binding(
                                get: { profile.modules.contains(module.id) },
                                set: { on in
                                    if on { profile.modules.append(module.id) } else { profile.modules.removeAll { $0 == module.id } }
                                }
                            )) {
                                Label(module.title, systemImage: module.icon)
                            }
                        }
                        Toggle("Zeitplan", isOn: Binding(
                            get: { profile.schedule != nil },
                            set: { profile.schedule = $0 ? ProfileSchedule(weekdays: [2, 3, 4, 5, 6], startMinutes: 8 * 60, endMinutes: 16 * 60) : nil }
                        ))
                        if let schedule = profile.schedule {
                            HStack(spacing: 4) {
                                ForEach(weekdayNames, id: \.0) { day, name in
                                    Toggle(name, isOn: Binding(
                                        get: { schedule.weekdays.contains(day) },
                                        set: { on in
                                            if on { profile.schedule?.weekdays.insert(day) } else { profile.schedule?.weekdays.remove(day) }
                                        }
                                    ))
                                    .toggleStyle(.button)
                                    .controlSize(.small)
                                }
                            }
                            Stepper("Von \(ProfileLogic.format(minutes: schedule.startMinutes))",
                                    value: Binding(get: { schedule.startMinutes }, set: { profile.schedule?.startMinutes = $0 }),
                                    in: 0...(24 * 60 - 15), step: 15)
                            Stepper("Bis \(ProfileLogic.format(minutes: schedule.endMinutes))",
                                    value: Binding(get: { schedule.endMinutes }, set: { profile.schedule?.endMinutes = $0 }),
                                    in: 15...(24 * 60), step: 15)
                        }
                        Button("Profil löschen", role: .destructive) {
                            settings.profiles.removeAll { $0.id == profile.id }
                        }
                    } label: {
                        Label(profile.name, systemImage: profile.symbol)
                    }
                }
            }

            Section {
                Button("Profil hinzufügen") {
                    let profile = NotchProfile(name: String(localized: "Neues Profil"), symbol: "person.crop.circle",
                                               modules: modules.enabledModules.map(\.id), schedule: nil)
                    settings.profiles.append(profile)
                    editingID = profile.id
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Geschlossene Notch & HUD (Teil der Modul-Seite)

struct ClosedNotchSettingsSection: View {
    @Bindable var settings: AppSettings
    @State private var granted = AccessibilityPermission.isGranted

    var body: some View {
        Section {
            Toggle("Live Activities in der geschlossenen Notch", isOn: $settings.liveActivitiesEnabled)
            Toggle("Im Vollbild ausblenden (Filme, Spiele)", isOn: $settings.hideActivitiesInFullscreen)
                .disabled(!settings.liveActivitiesEnabled)
            Toggle("Downloads anzeigen", isOn: $settings.downloadActivityEnabled)
                .disabled(!settings.liveActivitiesEnabled)
            Toggle("HUD-Ersatz für Lautstärke und Helligkeit", isOn: $settings.hudEnabled)
                .onChange(of: settings.hudEnabled) { _, on in
                    if on, !AccessibilityPermission.isGranted { AccessibilityPermission.request() }
                    AppModel.shared.updateHUD()
                }
            if settings.hudEnabled, !granted {
                LabeledContent("Bedienungshilfen") {
                    Button("Recht erteilen …") { AccessibilityPermission.request() }
                }
            }
        } header: {
            Text("Geschlossene Notch")
        } footer: {
            Text("Live Activities: Musik, Timer, Laden, Kopfhörer verbunden und (optional) Downloads. „Downloads anzeigen“ fragt einmal nach Zugriff auf den Download-Ordner. Der HUD-Ersatz braucht „Bedienungshilfen“; die Tastaturbeleuchtung bleibt beim System.")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            granted = AccessibilityPermission.isGranted
            AppModel.shared.updateHUD()
        }
    }
}
