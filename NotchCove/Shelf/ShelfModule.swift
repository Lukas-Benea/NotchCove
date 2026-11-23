import AppKit
import SwiftUI

/// Auswahl und Bearbeitungszustand der Ablage.
@Observable
final class ShelfSelection {
    var selected: Set<UUID> = []
    var anchor: UUID?
    var renamingItemID: UUID?
    var renamingTabID: UUID?
}

/// Modul „Ablage“: Dateien, Bilder, Links und Text zwischenlagern und weiterziehen.
final class ShelfModule: NotchModule {
    static let moduleID = "shelf"
    let id = ShelfModule.moduleID
    let title = String(localized: "Ablage")
    let icon = "tray"

    let store: ShelfStore
    let actions: ShelfActions
    let settings: AppSettings
    let selection = ShelfSelection()
    let thumbnails = ThumbnailCache()
    var usesHorizontalScrolling: Bool { true }

    init(store: ShelfStore, actions: ShelfActions, settings: AppSettings) {
        self.store = store
        self.actions = actions
        self.settings = settings
    }

    func activate() {
        store.cleanUp(policy: settings.shelfCleanup)
    }

    func expandedView(island: NotchViewModel?) -> AnyView {
        AnyView(ShelfView(module: self, island: island))
    }

    var visibleItems: [ShelfItem] { store.items(inTab: store.currentTabID) }

    /// Ausgewählte Einträge in Anzeigereihenfolge
    var selectedIDs: [UUID] {
        visibleItems.map(\.id).filter(selection.selected.contains)
    }

    /// Kontext-Ziel: Auswahl, wenn der Eintrag dazugehört – sonst nur der Eintrag.
    func targets(for id: UUID) -> [UUID] {
        selection.selected.contains(id) ? selectedIDs : [id]
    }

    func handleKey(_ event: NSEvent, island: NotchViewModel) -> Bool {
        guard selection.renamingItemID == nil, selection.renamingTabID == nil else { return false }
        let command = event.modifierFlags.contains(.command)
        switch (event.keyCode, command) {
        case (49, false): // Leertaste
            let urls = selectedIDs.compactMap(store.item(withID:)).compactMap(store.fileURL(for:))
            QuickLookController.shared.toggle(urls)
            return true
        case (8, true): // ⌘C
            actions.copy(selectedIDs)
            return true
        case (0, true): // ⌘A
            selection.selected = Set(visibleItems.map(\.id))
            return true
        case (51, _), (117, _): // ⌫ / Entf
            store.remove(Set(selectedIDs))
            selection.selected.removeAll()
            return true
        case (36, false): // Return
            actions.open(selectedIDs)
            return true
        default:
            return false
        }
    }
}

// MARK: - Ansicht

private struct ShelfView: View {
    let module: ShelfModule
    let island: NotchViewModel?
    @Environment(\.themeStyle) private var style

    var body: some View {
        let store = module.store
        let items = module.visibleItems

        VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
            ShelfTabBar(module: module, island: island)

            if items.isEmpty {
                EmptyShelfView()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: Tokens.Spacing.xxs) {
                        ForEach(items, id: \.id) { item in
                            ShelfTile(item: item, module: module, island: island)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.35, dampingFraction: 0.8), value: items.map(\.id))
                }
                .scrollClipDisabled()
            }
        }
        .onChange(of: store.currentTabID) { module.selection.selected.removeAll() }
    }
}

private struct EmptyShelfView: View {
    @Environment(\.themeStyle) private var style

    var body: some View {
        HStack(spacing: Tokens.Spacing.s) {
            Image(systemName: "tray.and.arrow.down")
                .font(.subheadline)
                .imageScale(.large)
            Text("Dateien, Bilder, Links oder Text auf die Notch ziehen")
                .font(.subheadline)
        }
        .foregroundStyle(style.secondaryText)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
                .strokeBorder(style.separator.opacity(2.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
    }
}

// MARK: - Tabs

private struct ShelfTabBar: View {
    let module: ShelfModule
    let island: NotchViewModel?
    @Environment(\.themeStyle) private var style

    var body: some View {
        let store = module.store
        HStack(spacing: Tokens.Spacing.xxs) {
            ForEach(store.tabs, id: \.id) { tab in
                ShelfTabChip(tab: tab, module: module, island: island)
            }
            Button {
                let tab = store.addTab(name: String(localized: "Neuer Tab"))
                store.selectedTabID = tab.id
                module.selection.renamingTabID = tab.id
                island?.requestKeyboard()
            } label: {
                Image(systemName: "plus")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(style.secondaryText)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Neuer Tab")
            .accessibilityLabel("Neuer Tab")
            Spacer(minLength: 0)
            Text(verbatim: "\(module.visibleItems.count)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(style.tertiaryText)
                .accessibilityLabel("\(module.visibleItems.count) Einträge")
        }
        .frame(height: 22)
    }
}

private struct ShelfTabChip: View {
    let tab: ShelfTab
    let module: ShelfModule
    let island: NotchViewModel?
    @Environment(\.themeStyle) private var style
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        let store = module.store
        let isSelected = store.currentTabID == tab.id
        Group {
            if module.selection.renamingTabID == tab.id {
                TextField("Name", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.caption)
                    .frame(width: 90)
                    .focused($focused)
                    .onAppear { draft = tab.name; focused = true }
                    .onSubmit(commit)
                    .onExitCommand { module.selection.renamingTabID = nil }
            } else {
                Text(tab.name)
                    .font(.caption)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(isSelected ? style.primaryText : style.secondaryText)
        .padding(.horizontal, Tokens.Spacing.xs)
        .frame(height: 22)
        .background(Capsule().fill(isSelected ? style.selectedFill : .clear))
        .contentShape(Capsule())
        .onTapGesture { store.selectedTabID = tab.id }
        .onTapGesture(count: 2) {
            module.selection.renamingTabID = tab.id
            island?.requestKeyboard()
        }
        .contextMenu {
            Button("Umbenennen") {
                module.selection.renamingTabID = tab.id
                island?.requestKeyboard()
            }
            Button("Alle Einträge entfernen") { store.removeAll(inTab: tab.id) }
            if store.tabs.count > 1 {
                Divider()
                Button("Tab löschen") { store.deleteTab(tab.id) }
            }
        }
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
    }

    private func commit() {
        guard module.selection.renamingTabID == tab.id else { return }
        module.store.renameTab(tab.id, to: draft)
        module.selection.renamingTabID = nil
    }
}

// MARK: - Kachel

private struct ShelfTile: View {
    let item: ShelfItem
    let module: ShelfModule
    let island: NotchViewModel?

    @Environment(\.themeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var fileURL: URL? { module.store.fileURL(for: item) }
    private var isMissing: Bool { (item.kind == .file || item.kind == .ownedFile) && fileURL == nil }
    private var isSelected: Bool { module.selection.selected.contains(item.id) }
    private var isRenaming: Bool { module.selection.renamingItemID == item.id }
    private var justAdded: Bool { module.store.recentlyAddedIDs.contains(item.id) }

    var body: some View {
        VStack(spacing: Tokens.Spacing.xxs) {
            thumbnail
                .frame(width: 44, height: 44)
                .opacity(isMissing ? 0.4 : 1)
                .overlay(alignment: .bottomTrailing) {
                    if isMissing {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(style.secondaryText)
                    }
                }
            if isRenaming {
                TextField("Name", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .focused($focused)
                    .onAppear { draft = item.title; focused = true }
                    .onSubmit(commitRename)
                    .onExitCommand { module.selection.renamingItemID = nil }
                    .onChange(of: focused) { _, isFocused in if !isFocused { commitRename() } }
            } else {
                Text(item.title)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(isSelected ? style.primaryText : style.secondaryText)
            }
        }
        .frame(width: 72)
        .padding(.vertical, Tokens.Spacing.xxs + 2)
        .padding(.horizontal, Tokens.Spacing.xxs)
        .background {
            RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous)
                .fill(isSelected ? style.selectedFill : (isHovering ? style.hoverFill : .clear))
        }
        .overlay {
            if !isRenaming {
                TileInteractionView(
                    onClick: click,
                    onDoubleClick: { module.actions.open([item.id]) },
                    onHover: { hovering in withAnimation(Tokens.Motion.hover) { isHovering = hovering } },
                    dragWriters: { module.actions.pasteboardWriters(for: module.targets(for: item.id)) },
                    dragImage: { dragImage },
                    onDragStart: { island?.isDraggingOut = true },
                    onDragEnd: dragEnded,
                    menu: { view in ShelfMenuBuilder(module: module, island: island).menu(for: item.id, in: view) }
                )
            }
        }
        .scaleEffect(justAdded && !reduceMotion ? 1.08 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.5), value: justAdded)
        .help(helpText)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var thumbnail: some View {
        if let fileURL, let image = module.thumbnails.image(for: fileURL) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: placeholderSymbol)
                .font(.title2)
                .foregroundStyle(style.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous)
                        .fill(style.hoverFill)
                }
        }
    }

    private var placeholderSymbol: String {
        switch item.kind {
        case .link: "link"
        case .text: "text.alignleft"
        case .file, .ownedFile: isMissing ? "questionmark.folder" : "doc"
        }
    }

    private var dragImage: NSImage? {
        if let fileURL { return module.thumbnails.image(for: fileURL) ?? NSWorkspace.shared.icon(forFile: fileURL.path(percentEncoded: false)) }
        return NSImage(systemSymbolName: placeholderSymbol, accessibilityDescription: nil)
    }

    private var helpText: String {
        switch item.kind {
        case .link: item.urlString ?? item.title
        case .text: String((item.text ?? "").prefix(300))
        case .file, .ownedFile: fileURL?.path(percentEncoded: false) ?? String(localized: "\(item.title) – nicht gefunden")
        }
    }

    private func click(_ flags: NSEvent.ModifierFlags) {
        let selection = module.selection
        if flags.contains(.command) {
            if selection.selected.contains(item.id) { selection.selected.remove(item.id) } else { selection.selected.insert(item.id) }
            selection.anchor = item.id
        } else if flags.contains(.shift), let anchor = selection.anchor {
            let ids = module.visibleItems.map(\.id)
            if let a = ids.firstIndex(of: anchor), let b = ids.firstIndex(of: item.id) {
                selection.selected = Set(ids[min(a, b)...max(a, b)])
            }
        } else {
            selection.selected = [item.id]
            selection.anchor = item.id
        }
        // Für Leertaste (QuickLook), ⌘C, Löschen
        island?.requestKeyboard()
    }

    private func dragEnded(_ operation: NSDragOperation) {
        let ids = Set(module.targets(for: item.id))
        island?.isDraggingOut = false
        if module.settings.shelfRemoveAfterDragOut, !operation.isEmpty {
            module.store.remove(ids)
            module.selection.selected.subtract(ids)
        }
    }

    private func commitRename() {
        guard isRenaming else { return }
        module.store.rename(item.id, to: draft)
        module.selection.renamingItemID = nil
    }
}

// MARK: - Kontextmenü

private struct ShelfMenuBuilder {
    let module: ShelfModule
    let island: NotchViewModel?

    func menu(for id: UUID, in view: NSView) -> NSMenu {
        let targets = module.targets(for: id)
        let actions = module.actions
        let store = module.store
        let menu = NSMenu()
        let single = targets.count == 1

        menu.addItem(ClosureMenuItem(String(localized: "Öffnen"), symbol: "arrow.up.forward.app") { actions.open(targets) })
        if single {
            let apps = actions.applications(toOpen: id)
            if !apps.isEmpty {
                let item = NSMenuItem(title: String(localized: "Öffnen mit"), action: nil, keyEquivalent: "")
                item.image = NSImage(systemSymbolName: "arrow.up.right.square", accessibilityDescription: nil)
                let submenu = NSMenu()
                for app in apps.prefix(12) {
                    let entry = ClosureMenuItem(FileManager.default.displayName(atPath: app.path(percentEncoded: false))) {
                        actions.open(id, with: app)
                    }
                    let icon = NSWorkspace.shared.icon(forFile: app.path(percentEncoded: false))
                    icon.size = NSSize(width: 16, height: 16)
                    entry.image = icon
                    submenu.addItem(entry)
                }
                item.submenu = submenu
                menu.addItem(item)
            }
        }
        menu.addItem(ClosureMenuItem(String(localized: "Im Finder zeigen"), symbol: "folder") { actions.revealInFinder(targets) })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(String(localized: "Kopieren"), symbol: "doc.on.doc") { actions.copy(targets) })
        menu.addItem(ClosureMenuItem(String(localized: "Pfad kopieren"), symbol: "point.topleft.down.to.point.bottomright.curvepath") {
            actions.copyPath(targets)
        })
        menu.addItem(ClosureMenuItem("AirDrop", symbol: "dot.radiowaves.left.and.right") {
            actions.airDrop(actions.shareItems(for: targets))
        })
        menu.addItem(ClosureMenuItem(String(localized: "Teilen …"), symbol: "square.and.arrow.up") { [weak view] in
            guard let view else { return }
            actions.share(actions.shareItems(for: targets), from: view, rect: view.bounds)
        })
        menu.addItem(.separator())
        if single {
            menu.addItem(ClosureMenuItem(String(localized: "Umbenennen"), symbol: "pencil") {
                module.selection.renamingItemID = id
                island?.requestKeyboard()
            })
        }
        let otherTabs = store.tabs.filter { $0.id != store.currentTabID }
        if !otherTabs.isEmpty {
            let item = NSMenuItem(title: String(localized: "In Tab verschieben"), action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "arrow.right.square", accessibilityDescription: nil)
            let submenu = NSMenu()
            for tab in otherTabs {
                submenu.addItem(ClosureMenuItem(tab.name) {
                    store.move(Set(targets), toTab: tab.id)
                    module.selection.selected.subtract(targets)
                })
            }
            item.submenu = submenu
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(single ? String(localized: "Entfernen") : String(localized: "\(targets.count) Einträge entfernen"), symbol: "xmark.circle") {
            store.remove(Set(targets))
            module.selection.selected.subtract(targets)
        })
        return menu
    }
}
