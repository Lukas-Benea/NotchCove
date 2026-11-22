import AppKit
import SwiftUI

/// Ansichtszustand des Passwort-Moduls
@Observable
final class PasswordsViewState {
    var query = ""
    var selectedID: UUID?
    var editing: VaultItem?
    var showGenerator = false
    var revealPassword = false
    var showOnlyIssues = false
}

/// Modul „Passwörter“: Tresor im Schlüsselbund, Touch ID, 2FA-Codes, Generator, Check.
final class PasswordsModule: NotchModule {
    static let moduleID = "passwords"
    let id = PasswordsModule.moduleID
    let title = String(localized: "Passwörter")
    let icon = "key"

    let vault: VaultStore
    let settings: AppSettings
    let state = PasswordsViewState()
    private let report: (IslandMessage) -> Void

    init(vault: VaultStore, settings: AppSettings, report: @escaping (IslandMessage) -> Void) {
        self.vault = vault
        self.settings = settings
        self.report = report
    }

    func activate() {
        guard !AppInfo.isRunningTests else { return }
        vault.startObservingSystem()
    }

    func deactivate() { vault.lock() }

    func expandedView(island: NotchViewModel?) -> AnyView {
        AnyView(PasswordsView(module: self, island: island))
    }

    var issueReport: PasswordCheck.Report {
        settings.vaultCheckEnabled ? PasswordCheck.report(vault.items) : PasswordCheck.Report(weak: [], reused: [])
    }

    var visibleItems: [VaultItem] {
        let issues = state.showOnlyIssues ? issueReport.weak.union(issueReport.reused) : nil
        return vault.sortedItems.filter { item in
            if let issues, !issues.contains(item.id) { return false }
            return state.query.isEmpty || ClipboardLogic.matches("\(item.title) \(item.username) \(item.website)", query: state.query)
        }
    }

    /// Geheimnis kopieren: als vertraulich markiert, wird nach X Sekunden geleert.
    func copySecret(_ text: String, label: String) {
        guard !text.isEmpty else { return }
        SecureClipboard.copy(text, clearAfter: settings.vaultClipboardSeconds)
        vault.touch()
        report(IslandMessage(text: String(localized: "\(label) kopiert – wird in \(Int(settings.vaultClipboardSeconds)) s geleert"), symbol: "lock.fill"))
    }

    func copyPlain(_ text: String, label: String) {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        vault.touch()
        report(IslandMessage(text: "\(label) kopiert", symbol: "checkmark.circle"))
    }

    func handleKey(_ event: NSEvent, island: NotchViewModel) -> Bool {
        guard !vault.isLocked, state.editing == nil else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let items = visibleItems
        let index = state.selectedID.flatMap { id in items.firstIndex { $0.id == id } }
        switch event.keyCode {
        case 125, 126: // ↓ ↑
            guard !items.isEmpty else { return true }
            let next = event.keyCode == 125 ? min((index ?? -1) + 1, items.count - 1) : max((index ?? 1) - 1, 0)
            state.selectedID = items[next].id
            state.revealPassword = false
            vault.touch()
            return true
        case 8 where flags == [.command, .shift]: // ⇧⌘C = Benutzername
            if let index { copyPlain(items[index].username, label: String(localized: "Benutzername")) }
            return true
        case 8 where flags == .command, 36: // ⌘C oder ↩ = Passwort
            if let index { copySecret(items[index].password, label: String(localized: "Passwort")) }
            return true
        default:
            return false
        }
    }
}

// MARK: - Ansicht

private struct PasswordsView: View {
    let module: PasswordsModule
    let island: NotchViewModel?
    @Environment(\.themeStyle) private var style

    var body: some View {
        Group {
            if module.vault.isLocked {
                LockedView(module: module)
            } else if let editing = module.state.editing {
                ItemEditor(module: module, island: island, item: editing)
            } else {
                HStack(alignment: .top, spacing: Tokens.Spacing.m) {
                    ItemList(module: module, island: island)
                        .frame(width: 210)
                    if module.state.showGenerator, module.settings.vaultGeneratorEnabled {
                        GeneratorPanel(module: module, onUse: nil)
                    } else if let item = module.visibleItems.first(where: { $0.id == module.state.selectedID })
                                ?? module.visibleItems.first {
                        ItemDetail(module: module, island: island, item: item)
                    } else {
                        Text(module.vault.items.isEmpty ? String(localized: "Noch keine Einträge – mit + anlegen") : String(localized: "Keine Treffer"))
                            .font(.caption)
                            .foregroundStyle(style.secondaryText)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .onDisappear { module.vault.islandClosed() }
    }
}

private struct LockedView: View {
    let module: PasswordsModule
    @Environment(\.themeStyle) private var style

    var body: some View {
        HStack(spacing: Tokens.Spacing.m) {
            Image(systemName: "lock.fill")
                .font(.title2)
                .foregroundStyle(style.secondaryText)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text("Tresor gesperrt")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(style.primaryText)
                Text(module.vault.lastError ?? String(localized: "Passwörter liegen verschlüsselt im Schlüsselbund dieses Macs."))
                    .font(.subheadline)
                    .foregroundStyle(style.secondaryText)
            }
            Spacer(minLength: 0)
            Button {
                Task { await module.vault.unlock() }
            } label: {
                Label("Mit Touch ID entsperren", systemImage: "touchid")
            }
            .controlSize(.regular)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ItemList: View {
    let module: PasswordsModule
    let island: NotchViewModel?
    @Environment(\.themeStyle) private var style
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var state = module.state
        let report = module.issueReport
        VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
            HStack(spacing: Tokens.Spacing.xxs) {
                HStack(spacing: Tokens.Spacing.xxs) {
                    Image(systemName: "magnifyingglass").foregroundStyle(style.tertiaryText)
                    TextField("Suchen", text: $state.query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                }
                .font(.caption)
                .padding(.horizontal, Tokens.Spacing.xs)
                .frame(height: 22)
                .background(Capsule().fill(style.hoverFill))
                .simultaneousGesture(TapGesture().onEnded { island?.requestKeyboard(); searchFocused = true })

                SmallIcon(symbol: "plus", label: String(localized: "Neuer Eintrag")) {
                    state.editing = VaultItem(title: "")
                    island?.requestKeyboard()
                }
                if module.settings.vaultGeneratorEnabled {
                    SmallIcon(symbol: "dice", label: String(localized: "Passwort-Generator"), isActive: state.showGenerator) {
                        state.showGenerator.toggle()
                    }
                }
                SmallIcon(symbol: "lock", label: String(localized: "Jetzt sperren")) { module.vault.lock() }
            }
            if module.settings.vaultCheckEnabled, report.count > 0 {
                Button {
                    state.showOnlyIssues.toggle()
                } label: {
                    Label(state.showOnlyIssues ? String(localized: "Alle zeigen") : (report.count == 1 ? String(localized: "1 Hinweis") : String(localized: "\(report.count) Hinweise")),
                          systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
            }
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(module.visibleItems) { item in
                            ItemRow(item: item, isSelected: item.id == (state.selectedID ?? module.visibleItems.first?.id),
                                    hasIssue: report.weak.contains(item.id) || report.reused.contains(item.id)) {
                                state.selectedID = item.id
                                state.showGenerator = false
                                state.revealPassword = false
                                module.vault.touch()
                                island?.requestKeyboard()
                            }
                            .id(item.id)
                        }
                    }
                }
                .onChange(of: state.selectedID) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id) } }
                }
            }
        }
    }
}

private struct ItemRow: View {
    let item: VaultItem
    let isSelected: Bool
    let hasIssue: Bool
    let action: () -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        Button(action: action) {
            HStack(spacing: Tokens.Spacing.xs) {
                Text(String(item.title.prefix(1)).uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(style.primaryText)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(style.selectedFill))
                Text(item.title.isEmpty ? String(localized: "Ohne Titel") : item.title)
                    .font(.caption)
                    .foregroundStyle(isSelected ? style.primaryText : style.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if hasIssue {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, Tokens.Spacing.xs)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous)
                .fill(isSelected ? style.selectedFill : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ItemDetail: View {
    let module: PasswordsModule
    let island: NotchViewModel?
    let item: VaultItem
    @Environment(\.themeStyle) private var style

    var body: some View {
        let report = module.issueReport
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(style.primaryText)
                    .lineLimit(1)
                Spacer()
                SmallIcon(symbol: "pencil", label: String(localized: "Bearbeiten")) {
                    module.state.editing = item
                    island?.requestKeyboard()
                }
            }
            .frame(height: 20)
            if !item.username.isEmpty {
                FieldRow(label: String(localized: "Benutzer"), value: item.username, monospaced: false) {
                    module.copyPlain(item.username, label: String(localized: "Benutzername"))
                }
            }
            FieldRow(label: String(localized: "Passwort"),
                     value: module.state.revealPassword ? item.password : String(repeating: "•", count: min(item.password.count, 16)),
                     monospaced: true,
                     trailing: AnyView(SmallIcon(symbol: module.state.revealPassword ? "eye.slash" : "eye",
                                                 label: module.state.revealPassword ? String(localized: "Verbergen") : String(localized: "Anzeigen")) {
                         module.state.revealPassword.toggle()
                         module.vault.touch()
                     })) {
                module.copySecret(item.password, label: String(localized: "Passwort"))
            }
            if module.settings.vaultTOTPEnabled, let parameters = TOTP.parameters(from: item.totpSecret) {
                TOTPRow(parameters: parameters) { code in module.copySecret(code, label: String(localized: "2FA-Code")) }
            }
            if module.settings.vaultCheckEnabled {
                if report.reused.contains(item.id) {
                    Label("Dieses Passwort wird mehrfach verwendet", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                } else if report.weak.contains(item.id) {
                    Label("Schwaches Passwort", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            if let url = item.websiteURL {
                Button { NSWorkspace.shared.open(url) } label: {
                    Label(url.host() ?? item.website, systemImage: "safari")
                        .font(.caption)
                        .foregroundStyle(style.accent)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FieldRow: View {
    let label: String
    let value: String
    let monospaced: Bool
    var trailing: AnyView? = nil
    let copy: () -> Void
    @Environment(\.themeStyle) private var style
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: Tokens.Spacing.xs) {
            Text(label)
                .font(.caption)
                .foregroundStyle(style.secondaryText)
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(monospaced ? .caption.monospaced() : .caption)
                .foregroundStyle(style.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.disabled)
            Spacer(minLength: 0)
            trailing
            SmallIcon(symbol: "doc.on.doc", label: String(localized: "\(label) kopieren"), action: copy)
                .opacity(isHovering ? 1 : 0.6)
        }
        .padding(.horizontal, Tokens.Spacing.xs)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous)
            .fill(isHovering ? style.hoverFill : .clear))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2, perform: copy)
    }
}

private struct TOTPRow: View {
    let parameters: TOTP.Parameters
    let copy: (String) -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let code = TOTP.code(parameters, at: context.date)
            let remaining = TOTP.secondsRemaining(parameters, at: context.date)
            HStack(spacing: Tokens.Spacing.xs) {
                Text("2FA")
                    .font(.caption)
                    .foregroundStyle(style.secondaryText)
                    .frame(width: 64, alignment: .leading)
                Text(code.prefix(3) + " " + code.dropFirst(3))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(style.primaryText)
                ZStack {
                    Circle().stroke(style.selectedFill, lineWidth: 2)
                    Circle().trim(from: 0, to: remaining / parameters.period)
                        .stroke(remaining < 6 ? Color.orange : style.accent, lineWidth: 2)
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 12, height: 12)
                Spacer(minLength: 0)
                SmallIcon(symbol: "doc.on.doc", label: String(localized: "2FA-Code kopieren")) { copy(code) }
            }
            .padding(.horizontal, Tokens.Spacing.xs)
            .frame(height: 22)
        }
    }
}

// MARK: - Bearbeiten

private struct ItemEditor: View {
    let module: PasswordsModule
    let island: NotchViewModel?
    @State var item: VaultItem
    @Environment(\.themeStyle) private var style
    @FocusState private var focused: Bool

    init(module: PasswordsModule, island: NotchViewModel?, item: VaultItem) {
        self.module = module
        self.island = island
        _item = State(initialValue: item)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Tokens.Spacing.m) {
            VStack(spacing: 4) {
                EditorField(label: String(localized: "Name"), text: $item.title).focused($focused)
                EditorField(label: String(localized: "Benutzer"), text: $item.username)
                HStack(spacing: Tokens.Spacing.xxs) {
                    EditorField(label: String(localized: "Passwort"), text: $item.password, monospaced: true)
                    if module.settings.vaultGeneratorEnabled {
                        SmallIcon(symbol: "dice", label: String(localized: "Passwort erzeugen")) {
                            item.password = PasswordGenerator.generate(module.settings.generatorOptions)
                        }
                    }
                }
                if module.settings.vaultCheckEnabled, !item.password.isEmpty {
                    StrengthBar(strength: PasswordCheck.strength(item.password))
                }
            }
            VStack(spacing: 4) {
                EditorField(label: String(localized: "Webseite"), text: $item.website)
                if module.settings.vaultTOTPEnabled {
                    EditorField(label: String(localized: "2FA"), text: $item.totpSecret, placeholder: String(localized: "Schlüssel oder otpauth://"))
                }
                EditorField(label: String(localized: "Notiz"), text: $item.notes)
                HStack {
                    if module.vault.items.contains(where: { $0.id == item.id }) {
                        Button("Löschen", role: .destructive) {
                            module.vault.delete(item.id)
                            module.state.editing = nil
                        }
                        .controlSize(.small)
                    }
                    Spacer()
                    Button("Abbrechen") { module.state.editing = nil }
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                    Button("Sichern") {
                        if item.title.trimmingCharacters(in: .whitespaces).isEmpty {
                            item.title = item.websiteURL?.host() ?? String(localized: "Ohne Titel")
                        }
                        if module.vault.save(item) {
                            module.state.selectedID = item.id
                            module.state.editing = nil
                        }
                    }
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .onAppear {
            island?.requestKeyboard()
            focused = true
        }
    }
}

private struct EditorField: View {
    let label: String
    @Binding var text: String
    var monospaced = false
    var placeholder = ""
    @Environment(\.themeStyle) private var style

    var body: some View {
        HStack(spacing: Tokens.Spacing.xs) {
            Text(label)
                .font(.caption)
                .foregroundStyle(style.secondaryText)
                .frame(width: 58, alignment: .leading)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(monospaced ? .caption.monospaced() : .caption)
                .padding(.horizontal, Tokens.Spacing.xs)
                .frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(style.hoverFill))
        }
    }
}

private struct StrengthBar: View {
    let strength: PasswordCheck.Strength
    @Environment(\.themeStyle) private var style

    var color: Color {
        switch strength {
        case .weak: .red
        case .medium: .orange
        case .strong: .green
        }
    }

    var body: some View {
        HStack(spacing: Tokens.Spacing.xs) {
            Spacer().frame(width: 58)
            HStack(spacing: 2) {
                ForEach(0..<3) { index in
                    Capsule().fill(index <= strength.rawValue ? color : style.selectedFill)
                }
            }
            .frame(height: 4)
            Text(strength.title)
                .font(.caption)
                .foregroundStyle(style.secondaryText)
        }
    }
}

// MARK: - Generator

struct GeneratorPanel: View {
    let module: PasswordsModule
    let onUse: ((String) -> Void)?
    @Environment(\.themeStyle) private var style
    @State private var password = ""

    var body: some View {
        @Bindable var settings = module.settings
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(password)
                    .font(.callout.monospaced())
                    .foregroundStyle(style.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.disabled)
                Spacer()
                SmallIcon(symbol: "arrow.clockwise", label: String(localized: "Neu erzeugen"), action: regenerate)
                SmallIcon(symbol: "doc.on.doc", label: String(localized: "Kopieren")) { module.copySecret(password, label: String(localized: "Passwort")) }
            }
            .padding(.horizontal, Tokens.Spacing.xs)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous).fill(style.hoverFill))
            if module.settings.vaultCheckEnabled { StrengthBar(strength: PasswordCheck.strength(password)) }
            HStack {
                Text("Länge \(settings.generatorOptions.length)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(style.secondaryText)
                    .frame(width: 64, alignment: .leading)
                Slider(value: Binding(get: { Double(settings.generatorOptions.length) },
                                      set: { settings.generatorOptions.length = Int($0) }), in: 8...64, step: 1)
                    .controlSize(.mini)
            }
            HStack(spacing: Tokens.Spacing.s) {
                Toggle("A–Z", isOn: $settings.generatorOptions.uppercase)
                Toggle("a–z", isOn: $settings.generatorOptions.lowercase)
                Toggle("0–9", isOn: $settings.generatorOptions.digits)
                Toggle("#$%", isOn: $settings.generatorOptions.symbols)
                Toggle("Eindeutig", isOn: $settings.generatorOptions.avoidAmbiguous)
                    .help("Verwechselbare Zeichen wie 0/O und 1/l weglassen")
            }
            .toggleStyle(.checkbox)
            .font(.caption)
            .controlSize(.small)
        }
        .onAppear(perform: regenerate)
        .onChange(of: module.settings.generatorOptions) { regenerate() }
    }

    private func regenerate() {
        password = PasswordGenerator.generate(module.settings.generatorOptions)
    }
}

private struct SmallIcon: View {
    let symbol: String
    let label: String
    var isActive = false
    let action: () -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(isActive ? style.accent : style.secondaryText)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
