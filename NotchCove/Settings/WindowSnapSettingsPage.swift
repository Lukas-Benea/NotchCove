import KeyboardShortcuts
import SwiftUI

struct WindowSnapSettingsPage: View {
    @Bindable var settings: AppSettings
    @State private var granted = AccessibilityPermission.isGranted

    var body: some View {
        Form {
            Section {
                Toggle("Window Snap", isOn: $settings.snapEnabled)
                LabeledContent("Bedienungshilfen") {
                    if granted {
                        Label("Erlaubt", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                    } else {
                        Button("Recht erteilen …") { AccessibilityPermission.request() }
                    }
                }
            } footer: {
                Text("Ziehe ein Fenster an der Titelleiste zur Notch und halte es kurz. Unter der Notch klappen Kacheln auf – lass das Fenster über einer Kachel los.")
            }

            Section {
                Slider(value: $settings.snapDelay, in: 0...1) {
                    Text("Halten bis zum Aufklappen")
                } minimumValueLabel: { Text("") } maximumValueLabel: {
                    Text(settings.snapDelay == 0 ? "sofort" : String(localized: "\(settings.snapDelay.formatted(.number.precision(.fractionLength(2)))) s"))
                        .monospacedDigit()
                }
                Toggle("Vorschau des Zielbereichs zeigen", isOn: $settings.snapShowPreview)
                Slider(value: $settings.snapGap, in: 0...24, step: 2) {
                    Text("Abstand zwischen Fenstern")
                } minimumValueLabel: { Text("") } maximumValueLabel: {
                    Text("\(Int(settings.snapGap)) pt").monospacedDigit()
                }
            }
            .disabled(!settings.snapEnabled)

            Section {
                CustomZoneEditor(settings: settings)
            } header: {
                Text("Eigene Zonen")
            } footer: {
                Text("Im Raster einen Bereich aufziehen und benennen. Eigene Zonen erscheinen in der Kachel-Leiste und im Fenster-Tab.")
            }

            Section {
                KeyboardShortcuts.Recorder("Linke Hälfte", name: .snapLeft)
                KeyboardShortcuts.Recorder("Rechte Hälfte", name: .snapRight)
                KeyboardShortcuts.Recorder("Maximieren", name: .snapMaximize)
                KeyboardShortcuts.Recorder("Mitte", name: .snapCenter)
                KeyboardShortcuts.Recorder("Vorherige Größe", name: .snapRestore)
            } header: {
                Text("Tastenkürzel")
            } footer: {
                Text("Gelten für das vorderste Fenster.")
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            granted = AccessibilityPermission.isGranted
        }
    }
}

/// Raster 6 × 4 zum Aufziehen eigener Zonen.
private struct CustomZoneEditor: View {
    @Bindable var settings: AppSettings
    @State private var start: (column: Int, row: Int)?
    @State private var end: (column: Int, row: Int)?
    @State private var name = ""

    private let cell = CGSize(width: 44, height: 30)
    private var columns: Int { CustomSnapZone.columns }
    private var rows: Int { CustomSnapZone.rows }

    private var draft: CustomSnapZone? {
        guard let start, let end else { return nil }
        return CustomSnapZone.from(start: start, end: end, name: name)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Tokens.Spacing.l) {
            grid
            VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
                TextField("Name der Zone", text: $name)
                    .frame(width: 180)
                Button("Zone hinzufügen") {
                    guard var zone = draft else { return }
                    zone.name = name.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "Zone \(settings.customSnapZones.count + 1)") : name
                    settings.customSnapZones.append(zone)
                    start = nil; end = nil; name = ""
                }
                .disabled(draft == nil)
                Divider()
                if settings.customSnapZones.isEmpty {
                    Text("Noch keine eigenen Zonen").foregroundStyle(.secondary)
                }
                ForEach(settings.customSnapZones) { zone in
                    HStack {
                        SnapTile(layout: zone.layout, isHovered: false, size: CGSize(width: 36, height: 24))
                            .environment(\.themeStyle, ThemeStyle(surface: .light, colorScheme: .light, accent: .accentColor))
                        Text(zone.name)
                        Spacer()
                        Button {
                            settings.customSnapZones.removeAll { $0.id == zone.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("\(zone.name) entfernen")
                    }
                }
            }
        }
        .padding(.vertical, Tokens.Spacing.xs)
    }

    private var grid: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 2) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: 2) {
                        ForEach(0..<columns, id: \.self) { column in
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isSelected(column: column, row: row) ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.07))
                                .frame(width: cell.width, height: cell.height)
                        }
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if start == nil || value.translation == .zero { start = cellAt(value.startLocation) }
                    end = cellAt(value.location)
                }
        )
        .accessibilityLabel("Raster zum Zeichnen einer Zone")
    }

    private func cellAt(_ point: CGPoint) -> (column: Int, row: Int) {
        (min(max(Int(point.x / (cell.width + 2)), 0), columns - 1), min(max(Int(point.y / (cell.height + 2)), 0), rows - 1))
    }

    private func isSelected(column: Int, row: Int) -> Bool {
        guard let zone = draft else { return false }
        return (zone.column..<(zone.column + zone.columnSpan)).contains(column) && (zone.row..<(zone.row + zone.rowSpan)).contains(row)
    }
}
