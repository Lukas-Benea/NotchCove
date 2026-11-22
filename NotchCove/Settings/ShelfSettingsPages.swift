import SwiftUI

// MARK: - Ablage

struct ShelfSettingsPage: View {
    @Bindable var settings: AppSettings
    let shelf: ShelfStore
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section {
                Picker("Einträge automatisch entfernen", selection: $settings.shelfCleanup) {
                    ForEach(ShelfCleanupPolicy.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Nach dem Herausziehen entfernen", isOn: $settings.shelfRemoveAfterDragOut)
            } footer: {
                Text("Dateien werden nicht kopiert, sondern nur verknüpft. Die Originale bleiben immer unverändert – auch beim Entfernen aus der Ablage.")
            }

            Section("Tabs") {
                ForEach(shelf.tabs, id: \.id) { tab in
                    LabeledContent(tab.name) {
                        Text("\(shelf.items(inTab: tab.id).count) Einträge")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Button("Ablage leeren …", role: .destructive) { confirmClear = true }
                    .disabled(shelf.items.isEmpty)
            } footer: {
                Text("Entfernt alle Einträge aus allen Tabs. Deine Dateien bleiben, wo sie sind.")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Alle \(shelf.items.count) Einträge aus der Ablage entfernen?", isPresented: $confirmClear) {
            Button("Ablage leeren", role: .destructive) { shelf.remove(Set(shelf.items.map(\.id))) }
        }
    }
}

// MARK: - Drop-Zonen & Aktionen

struct DropZoneSettingsPage: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section {
                ReorderableToggleList(
                    ids: settings.dropZoneLayout.order,
                    title: { DropZoneKind(rawValue: $0)?.title ?? $0 },
                    symbol: { DropZoneKind(rawValue: $0)?.symbol ?? "questionmark" },
                    isOn: { settings.dropZoneLayout.isEnabled($0) },
                    setOn: { settings.dropZoneLayout.setEnabled($1, for: $0) },
                    move: { settings.dropZoneLayout.move(fromOffsets: $0, toOffset: $1) }
                )
            } header: {
                Text("Felder beim Ziehen über die Notch")
            } footer: {
                Text("Zum Umsortieren ziehen.")
            }

            Section {
                Picker("Darstellung", selection: $settings.dropActionPresentation) {
                    ForEach(DropActionPresentation.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                Picker("Ergebnis ablegen", selection: $settings.dropResultLocation) {
                    ForEach(DropResultLocation.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Aktionen")
            } footer: {
                Text("„Ein Feld“: Nach dem Ablegen erscheinen nur die Aktionen, die zur Datei passen. „Jede Aktion“: Alle eingeschalteten Aktionen sind direkt eigene Felder. Originale werden nie überschrieben.")
            }

            Section {
                ReorderableToggleList(
                    ids: settings.dropActionLayout.order,
                    title: { DropAction(rawValue: $0).map(Self.longTitle) ?? $0 },
                    symbol: { DropAction(rawValue: $0)?.symbol ?? "questionmark" },
                    isOn: { settings.dropActionLayout.isEnabled($0) },
                    setOn: { settings.dropActionLayout.setEnabled($1, for: $0) },
                    move: { settings.dropActionLayout.move(fromOffsets: $0, toOffset: $1) },
                    isAvailable: { id in
                        guard let type = DropAction(rawValue: id)?.targetType else { return true }
                        return DropActionLogic.canWrite(type)
                    }
                )
            } header: {
                Text("Verfügbare Aktionen")
            }

            Section("Optionen") {
                Slider(value: $settings.jpegQuality, in: 0.3...1) {
                    Text("JPEG/HEIC-Qualität")
                } minimumValueLabel: { Text("") } maximumValueLabel: {
                    Text(settings.jpegQuality, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }
                Picker("Verkleinern auf", selection: $settings.resizeMaxEdge) {
                    ForEach([1024.0, 1280, 1600, 1920, 2560, 3840], id: \.self) { edge in
                        Text("\(Int(edge)) px längste Kante").tag(edge)
                    }
                }
                FavoriteFoldersList(settings: settings)
            }
        }
        .formStyle(.grouped)
    }

    private static func longTitle(_ action: DropAction) -> String {
        action.targetType != nil ? String(localized: "In \(action.title) umwandeln") : action.title
    }
}

/// Liste mit Ziehen-zum-Sortieren und Schaltern (Module, Zonen, Aktionen).
struct ReorderableToggleList: View {
    let ids: [String]
    let title: (String) -> String
    let symbol: (String) -> String
    let isOn: (String) -> Bool
    let setOn: (String, Bool) -> Void
    let move: (IndexSet, Int) -> Void
    var isAvailable: (String) -> Bool = { _ in true }

    var body: some View {
        List {
            ForEach(ids, id: \.self) { id in
                HStack(spacing: Tokens.Spacing.s) {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.tertiary)
                    Image(systemName: symbol(id))
                        .frame(width: 20)
                        .foregroundStyle(.secondary)
                    Text(title(id))
                    if !isAvailable(id) {
                        Text("auf diesem Mac nicht verfügbar")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Toggle(title(id), isOn: Binding(get: { isOn(id) }, set: { setOn(id, $0) }))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .disabled(!isAvailable(id))
                }
                .padding(.vertical, Tokens.Spacing.xxs)
            }
            .onMove(perform: move)
        }
        .frame(minHeight: CGFloat(ids.count) * 36)
        .scrollDisabled(true)
    }
}

private struct FavoriteFoldersList: View {
    @Bindable var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
            HStack {
                Text("Lieblingsordner für „Kopieren/Verschieben nach …“")
                Spacer()
                Button("Hinzufügen …") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.allowsMultipleSelection = true
                    guard panel.runModal() == .OK else { return }
                    for url in panel.urls where !settings.favoriteFolders.contains(url.path(percentEncoded: false)) {
                        settings.favoriteFolders.append(url.path(percentEncoded: false))
                    }
                }
            }
            ForEach(settings.favoriteFolders, id: \.self) { path in
                HStack(spacing: Tokens.Spacing.xs) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                        .resizable()
                        .frame(width: 18, height: 18)
                    Text(FileManager.default.displayName(atPath: path))
                    Spacer()
                    Button {
                        settings.favoriteFolders.removeAll { $0 == path }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Entfernen")
                }
            }
        }
    }
}
