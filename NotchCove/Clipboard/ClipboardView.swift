import AppKit
import ImageIO
import SwiftUI

struct ClipboardView: View {
    let module: ClipboardModule
    let island: NotchViewModel?
    @Environment(\.themeStyle) private var style

    var body: some View {
        let state = module.state
        VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
            ClipboardToolbar(module: module, island: island)
            Group {
                if let editing = state.editing {
                    ClipEditor(module: module, island: island, editing: editing)
                } else if state.mode == .history {
                    historyContent
                } else {
                    snippetContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var historyContent: some View {
        let entries = module.visibleEntries
        if entries.isEmpty {
            ClipEmptyState(
                symbol: module.settings.clipboardPaused ? "eye.slash" : (module.store.entries.isEmpty ? "clipboard" : "magnifyingglass"),
                text: module.settings.clipboardPaused
                    ? String(localized: "Privat-Modus: Es wird nichts aufgezeichnet")
                    : (module.store.entries.isEmpty ? String(localized: "Kopiere etwas – es erscheint hier") : String(localized: "Keine Treffer"))
            )
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: Tokens.Spacing.xs) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            ClipCard(entry: entry, index: index, module: module, island: island)
                                .id(entry.id)
                        }
                    }
                }
                .scrollClipDisabled()
                .onChange(of: module.state.cursor) { _, cursor in
                    guard let cursor else { return }
                    withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(cursor, anchor: .center) }
                }
            }
        }
    }

    @ViewBuilder private var snippetContent: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: Tokens.Spacing.xs) {
                NewSnippetCard {
                    module.state.editing = .snippet(nil)
                    island?.requestKeyboard()
                }
                ForEach(Array(module.visibleSnippets.enumerated()), id: \.element.id) { index, snippet in
                    SnippetCard(snippet: snippet, index: index, module: module, island: island)
                }
            }
        }
        .scrollClipDisabled()
    }
}

// MARK: - Werkzeugleiste

private struct ClipboardToolbar: View {
    let module: ClipboardModule
    let island: NotchViewModel?
    @Environment(\.themeStyle) private var style
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var state = module.state
        let settings = module.settings
        HStack(spacing: Tokens.Spacing.xs) {
            ModeChip(title: String(localized: "Verlauf"), isSelected: state.mode == .history) { state.mode = .history }
            ModeChip(title: String(localized: "Snippets"), isSelected: state.mode == .snippets) { state.mode = .snippets }

            HStack(spacing: Tokens.Spacing.xxs) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(style.tertiaryText)
                TextField("Suchen", text: $state.query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onSubmit {} // Return wird vom Modul verarbeitet
            }
            .font(.caption)
            .padding(.horizontal, Tokens.Spacing.xs)
            .frame(height: 22)
            .background(Capsule().fill(style.hoverFill))
            .simultaneousGesture(TapGesture().onEnded { island?.requestKeyboard(); searchFocused = true })
            .onChange(of: state.focusSearchRequest) { searchFocused = true }

            if state.mode == .history { filterMenu }

            ToolbarIcon(symbol: "square.stack", label: settings.pasteStackEnabled
                        ? String(localized: "Paste-Stapel an (\(state.pasteStack.count))") : "Paste-Stapel",
                        isActive: settings.pasteStackEnabled) {
                settings.pasteStackEnabled.toggle()
                if !settings.pasteStackEnabled { state.pasteStack.clear() }
            }
            ToolbarIcon(symbol: settings.clipboardPaused ? "eye.slash" : "eye",
                        label: settings.clipboardPaused ? String(localized: "Privat-Modus beenden") : String(localized: "Privat-Modus: Aufnahme pausieren"),
                        isActive: settings.clipboardPaused) {
                settings.clipboardPaused.toggle()
            }
            moreMenu
        }
        .frame(height: 24)
    }

    private var filterMenu: some View {
        let state = module.state
        return Menu {
            Picker("Typ", selection: Binding(get: { state.kindFilter }, set: { state.kindFilter = $0 })) {
                Text("Alle Typen").tag(ClipKind?.none)
                ForEach(ClipKind.allCases) { Label($0.title, systemImage: $0.symbol).tag(ClipKind?.some($0)) }
            }
            Picker("App", selection: Binding(get: { state.appFilter }, set: { state.appFilter = $0 })) {
                Text("Alle Apps").tag(String?.none)
                ForEach(module.store.sourceApps, id: \.bundleID) { Text($0.name).tag(String?.some($0.bundleID)) }
            }
            Picker("Zeitraum", selection: Binding(get: { state.dateFilter }, set: { state.dateFilter = $0 })) {
                ForEach(ClipboardLogic.DateFilter.allCases) { Text($0.title).tag($0) }
            }
            if state.hasFilter {
                Divider()
                Button("Filter zurücksetzen") {
                    state.kindFilter = nil
                    state.appFilter = nil
                    state.dateFilter = .all
                }
            }
        } label: {
            Image(systemName: state.hasFilter ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .foregroundStyle(state.hasFilter ? style.accent : style.secondaryText)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Filtern")
        .accessibilityLabel("Filtern")
    }

    private var moreMenu: some View {
        Menu {
            Button("Alles außer Gepinntem löschen") { module.store.deleteAllUnpinned() }
                .disabled(module.store.entries.allSatisfy(\.isPinned))
            if !AccessibilityPermission.isGranted {
                Divider()
                Button("Direktes Einfügen erlauben …") { AccessibilityPermission.request() }
            }
            Divider()
            Button("Einstellungen der Zwischenablage …") {
                island?.close()
                SettingsWindowController.shared.show(page: .clipboard)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(style.secondaryText)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Mehr")
        .accessibilityLabel("Mehr")
    }
}

private struct ModeChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .foregroundStyle(isSelected ? style.primaryText : style.secondaryText)
                .padding(.horizontal, Tokens.Spacing.xs)
                .frame(height: 22)
                .background(Capsule().fill(isSelected ? style.selectedFill : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ToolbarIcon: View {
    let symbol: String
    let label: String
    let isActive: Bool
    let action: () -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(isActive ? style.accent : style.secondaryText)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct ClipEmptyState: View {
    let symbol: String
    let text: String
    @Environment(\.themeStyle) private var style

    var body: some View {
        HStack(spacing: Tokens.Spacing.s) {
            Image(systemName: symbol).imageScale(.large)
            Text(text)
        }
        .font(.subheadline)
        .foregroundStyle(style.secondaryText)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
                .strokeBorder(style.separator.opacity(2.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
    }
}

// MARK: - Karten

private let cardSize = CGSize(width: 148, height: 74)

private struct CardChrome<Content: View>: View {
    let isSelected: Bool
    let isCursor: Bool
    let isHovering: Bool
    @ViewBuilder let content: Content
    @Environment(\.themeStyle) private var style

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
        content
            .padding(Tokens.Spacing.xs)
            .frame(width: cardSize.width, height: cardSize.height, alignment: .topLeading)
            .background(shape.fill(isSelected ? style.selectedFill : (isHovering ? style.selectedFill.opacity(0.8) : style.hoverFill)))
            .overlay(shape.strokeBorder(isCursor ? style.accent : .clear, lineWidth: 1.5))
            .clipShape(shape)
    }
}

private struct ClipCard: View {
    let entry: ClipEntry
    let index: Int
    let module: ClipboardModule
    let island: NotchViewModel?

    @Environment(\.themeStyle) private var style
    @State private var isHovering = false

    var body: some View {
        let state = module.state
        CardChrome(isSelected: state.selected.contains(entry.id), isCursor: state.cursor == entry.id, isHovering: isHovering) {
            ClipPreview(entry: entry, store: module.store)
        }
        .overlay(alignment: .topTrailing) {
            if entry.isPinned {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundStyle(style.secondaryText)
                    .padding(6)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if index < 9 {
                Text(verbatim: "⌘\(index + 1)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(style.tertiaryText)
                    .padding(6)
            }
        }
        .overlay {
            TileInteractionView(
                onClick: { flags in
                    module.activateEntry(entry.id, flags: flags)
                },
                onDoubleClick: { module.paste.paste(entry.id) },
                onHover: { hovering in withAnimation(Tokens.Motion.hover) { isHovering = hovering } },
                dragWriters: { module.pasteboardWriters(for: module.targets(for: entry.id)) },
                dragImage: { NSImage(systemSymbolName: entry.kind.symbol, accessibilityDescription: nil) },
                onDragStart: { island?.isDraggingOut = true },
                onDragEnd: { _ in island?.isDraggingOut = false },
                menu: { view in ClipMenuBuilder(module: module, island: island).menu(for: entry.id) }
            )
        }
        .help(hoverInfo)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        let preview = String((entry.text ?? "").prefix(80))
        return "\(entry.kind.title): \(preview)"
    }

    /// Quell-App, Typ, Zeichen, wie oft eingefügt, Zeitpunkt
    private var hoverInfo: String {
        var parts: [String] = []
        if let app = entry.sourceAppName { parts.append(app) }
        parts.append(entry.kind.title)
        if entry.kind != .image, entry.kind != .files {
            parts.append(String(localized: "\(entry.characterCount.formatted()) Zeichen"))
        }
        if entry.kind == .files { parts.append("\(entry.filePaths.count) Datei(en)") }
        if entry.pasteCount > 0 { parts.append(String(localized: "\(entry.pasteCount)× eingefügt")) }
        parts.append(entry.lastUsedAt.formatted(.relative(presentation: .named)))
        var info = parts.joined(separator: " · ")
        if entry.kind == .text || entry.kind == .richText, let text = entry.text {
            info += "\n\n" + String(text.prefix(400))
        }
        return info
    }
}

private struct ClipPreview: View {
    let entry: ClipEntry
    let store: ClipboardStore
    @Environment(\.themeStyle) private var style

    var body: some View {
        switch entry.kind {
        case .image:
            if let url = store.imageURL(for: entry), let image = ClipImageCache.shared.thumbnail(for: url) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: cardSize.width, height: cardSize.height)
                    .padding(-Tokens.Spacing.xs)
                    .clipped()
            } else {
                label(symbol: "photo", text: String(localized: "Bild"))
            }
        case .color:
            HStack(spacing: Tokens.Spacing.xs) {
                Circle()
                    .fill(colorValue)
                    .overlay(Circle().strokeBorder(style.separator.opacity(3), lineWidth: 0.5))
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.text ?? "")
                        .font(.caption.monospaced())
                        .foregroundStyle(style.primaryText)
                    if let rgba = ClipboardLogic.parseColor(entry.text ?? "") {
                        Text(rgba.rgbString)
                            .font(.caption)
                            .foregroundStyle(style.secondaryText)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        case .link:
            let url = entry.text.flatMap(URL.init(string:))
            VStack(alignment: .leading, spacing: 2) {
                Label(url.map(ShelfLogic.title(forLink:)) ?? String(localized: "Link"), systemImage: "link")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(style.primaryText)
                Text(url?.path() ?? entry.text ?? "")
                    .font(.caption)
                    .foregroundStyle(style.secondaryText)
                    .lineLimit(2)
            }
        case .files:
            let paths = entry.filePaths
            HStack(spacing: Tokens.Spacing.xs) {
                if let first = paths.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: first))
                        .resizable()
                        .frame(width: 32, height: 32)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(paths.first.map { ($0 as NSString).lastPathComponent } ?? "")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(style.primaryText)
                        .lineLimit(2)
                    if paths.count > 1 {
                        Text("+\(paths.count - 1) weitere")
                            .font(.caption)
                            .foregroundStyle(style.secondaryText)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        case .text, .richText:
            let isCode = entry.format == .code || entry.format == .json
            Text(previewText)
                .font(isCode ? .caption.monospaced() : .caption)
                .foregroundStyle(style.primaryText)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.trailing, entry.isPinned ? 12 : 0)
        }
    }

    private var previewText: String {
        (entry.text ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isNewline).prefix(4).joined(separator: "\n")
    }

    private var colorValue: Color {
        guard let rgba = ClipboardLogic.parseColor(entry.text ?? "") else { return .clear }
        return Color(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: rgba.alpha)
    }

    private func label(symbol: String, text: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(style.secondaryText)
    }
}

private struct SnippetCard: View {
    let snippet: ClipSnippet
    let index: Int
    let module: ClipboardModule
    let island: NotchViewModel?
    @Environment(\.themeStyle) private var style
    @State private var isHovering = false

    var body: some View {
        CardChrome(isSelected: module.state.selected.contains(snippet.id),
                   isCursor: module.state.cursor == snippet.id, isHovering: isHovering) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Tokens.Spacing.xxs) {
                    if ClipboardLogic.containsPlaceholder(snippet.body) {
                        Image(systemName: "curlybraces")
                            .foregroundStyle(style.accent)
                    }
                    Text(snippet.title)
                        .lineLimit(1)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(style.primaryText)
                Text(snippet.body)
                    .font(.caption)
                    .foregroundStyle(style.secondaryText)
                    .lineLimit(2)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if index < 9 {
                Text(verbatim: "⌘\(index + 1)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(style.tertiaryText)
                    .padding(6)
            }
        }
        .overlay {
            TileInteractionView(
                onClick: { flags in
                    module.state.cursor = snippet.id
                    module.state.selected = [snippet.id]
                    module.useSnippet(snippet, paste: flags.contains(.command))
                },
                onDoubleClick: { module.useSnippet(snippet, paste: true) },
                onHover: { hovering in withAnimation(Tokens.Motion.hover) { isHovering = hovering } },
                dragWriters: { [module.snippetText(snippet) as NSString] },
                dragImage: { NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: nil) },
                onDragStart: { island?.isDraggingOut = true },
                onDragEnd: { _ in island?.isDraggingOut = false },
                menu: { _ in
                    let menu = NSMenu()
                    menu.addItem(ClosureMenuItem(String(localized: "Einfügen"), symbol: "arrow.down.doc") { module.useSnippet(snippet, paste: true) })
                    menu.addItem(ClosureMenuItem(String(localized: "Kopieren"), symbol: "doc.on.doc") { module.useSnippet(snippet, paste: false) })
                    menu.addItem(.separator())
                    menu.addItem(ClosureMenuItem(String(localized: "Bearbeiten"), symbol: "pencil") {
                        module.state.editing = .snippet(snippet.id)
                        island?.requestKeyboard()
                    })
                    menu.addItem(ClosureMenuItem(String(localized: "Löschen"), symbol: "trash") { module.store.deleteSnippet(snippet.id) })
                    return menu
                }
            )
        }
        .help("\(snippet.title)\n\n\(snippet.body)\n\n{{text}} wird durch die aktuelle Zwischenablage ersetzt.")
    }
}

private struct NewSnippetCard: View {
    let action: () -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        Button(action: action) {
            VStack(spacing: Tokens.Spacing.xxs) {
                Image(systemName: "plus")
                Text("Neues Snippet")
            }
            .font(.caption)
            .foregroundStyle(style.secondaryText)
            .frame(width: 110, height: cardSize.height)
            .background {
                RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
                    .strokeBorder(style.separator.opacity(2.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Bearbeiten

private struct ClipEditor: View {
    let module: ClipboardModule
    let island: NotchViewModel?
    let editing: ClipboardViewState.Editing

    @Environment(\.themeStyle) private var style
    @State private var title = ""
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Tokens.Spacing.s) {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                if case .snippet = editing {
                    TextField("Titel", text: $title)
                        .textFieldStyle(.plain)
                        .font(.caption.weight(.semibold))
                }
                TextEditor(text: $text)
                    .font(.caption.monospaced())
                    .scrollContentBackground(.hidden)
                    .focused($focused)
            }
            .padding(Tokens.Spacing.xs)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(style.hoverFill))

            VStack(spacing: Tokens.Spacing.xs) {
                Button("Sichern", action: save)
                    .keyboardShortcut(.return, modifiers: .command)
                Button("Abbrechen") { module.state.editing = nil }
                    .keyboardShortcut(.cancelAction)
                Spacer(minLength: 0)
                if case .snippet = editing {
                    Text("{{text}} = Zwischenablage")
                        .font(.caption)
                        .foregroundStyle(style.tertiaryText)
                        .multilineTextAlignment(.trailing)
                }
            }
            .controlSize(.small)
            .frame(width: 110)
        }
        .onAppear(perform: load)
    }

    private func load() {
        switch editing {
        case .entry(let id):
            text = module.store.entry(withID: id)?.text ?? ""
        case .snippet(let id):
            let snippet = id.flatMap { id in module.store.snippets.first { $0.id == id } }
            title = snippet?.title ?? ""
            text = snippet?.body ?? ""
        }
        island?.requestKeyboard()
        focused = true
    }

    private func save() {
        switch editing {
        case .entry(let id):
            module.store.updateText(id, to: text)
        case .snippet(let id?):
            module.store.updateSnippet(id, title: title, body: text)
        case .snippet(nil):
            let snippet = module.store.addSnippet(title: title.isEmpty ? ShelfLogic.title(forText: text, limit: 30) : title, body: text)
            module.state.cursor = snippet.id
        }
        module.state.editing = nil
    }
}

// MARK: - Kontextmenü

private struct ClipMenuBuilder {
    let module: ClipboardModule
    let island: NotchViewModel?

    func menu(for id: UUID) -> NSMenu {
        let targets = module.targets(for: id)
        let store = module.store
        let paste = module.paste
        let menu = NSMenu()
        guard let entry = store.entry(withID: id) else { return menu }
        let isText = [.text, .richText, .link, .color].contains(entry.kind)

        if targets.count > 1 {
            menu.addItem(ClosureMenuItem(String(localized: "Als ein Block kopieren"), symbol: "square.stack.3d.down.right") {
                module.copyCombined(targets, headings: false)
            })
            menu.addItem(ClosureMenuItem(String(localized: "Mit Überschriften kopieren (Markdown)"), symbol: "number") {
                module.copyCombined(targets, headings: true)
            })
            menu.addItem(.separator())
        } else {
            menu.addItem(ClosureMenuItem(String(localized: "Einfügen"), symbol: "arrow.down.doc") { paste.paste(id) })
            if entry.kind == .richText {
                menu.addItem(ClosureMenuItem(String(localized: "Als reiner Text einfügen"), symbol: "textformat") { paste.paste(id, plain: true) })
            }
            menu.addItem(ClosureMenuItem(String(localized: "Kopieren"), symbol: "doc.on.doc") { paste.copy(id) })
            if entry.kind == .richText {
                menu.addItem(ClosureMenuItem(String(localized: "Formatierung entfernen"), symbol: "eraser") { paste.copy(id, plain: true) })
            }
            if entry.kind == .text || entry.kind == .richText {
                menu.addItem(ClosureMenuItem(String(localized: "Als Codeblock kopieren"), symbol: "chevron.left.forwardslash.chevron.right") {
                    module.copyAsCodeBlock(id)
                })
            }
            menu.addItem(.separator())
        }

        let allPinned = targets.compactMap(store.entry(withID:)).allSatisfy(\.isPinned)
        menu.addItem(ClosureMenuItem(allPinned ? String(localized: "Lösen") : String(localized: "Pinnen"), symbol: allPinned ? "pin.slash" : "pin",
                                     keyEquivalent: "") { store.togglePin(Set(targets)) })
        if targets.count == 1, isText {
            menu.addItem(ClosureMenuItem(String(localized: "Bearbeiten"), symbol: "pencil") {
                module.state.editing = .entry(id)
                island?.requestKeyboard()
            })
            menu.addItem(ClosureMenuItem(String(localized: "Als Snippet speichern"), symbol: "text.badge.plus") {
                module.saveAsSnippet(id)
                island?.requestKeyboard()
            })
        }
        if targets.count == 1, entry.kind == .text || entry.kind == .richText,
           module.settings.aiActionsEnabled, LocalAI.isAvailable {
            let item = NSMenuItem(title: String(localized: "Apple Intelligence"), action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "apple.intelligence", accessibilityDescription: nil)
                ?? NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
            let submenu = NSMenu()
            for action in LocalAI.Action.allCases {
                submenu.addItem(ClosureMenuItem(action.title, symbol: action.symbol) { module.runAI(action, on: id) })
            }
            item.submenu = submenu
            menu.addItem(item)
        }
        menu.addItem(ClosureMenuItem(String(localized: "In die Ablage legen"), symbol: "tray.and.arrow.down") { module.addToShelf(targets) })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(targets.count == 1 ? String(localized: "Löschen") : String(localized: "\(targets.count) Einträge löschen"), symbol: "trash") {
            store.delete(Set(targets))
            module.state.selected.subtract(targets)
        })
        return menu
    }
}

/// Verkleinerte Vorschaubilder für Bild-Einträge (nicht bei jedem Zeichnen das ganze PNG laden).
final class ClipImageCache {
    static let shared = ClipImageCache()
    private let cache = NSCache<NSURL, NSImage>()

    init() { cache.countLimit = 120 }

    func thumbnail(for url: URL) -> NSImage? {
        if let image = cache.object(forKey: url as NSURL) { return image }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 320,
              ] as CFDictionary) else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}
