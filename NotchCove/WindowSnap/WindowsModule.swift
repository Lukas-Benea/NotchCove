import AppKit
import SwiftUI

/// Modul „Fenster“: Fenster der zuletzt aktiven App anordnen und in der Größe ändern.
final class WindowsModule: NotchModule {
    static let moduleID = "windows"
    let id = WindowsModule.moduleID
    let title = String(localized: "Fenster")
    let icon = "rectangle.split.2x1"

    let snapper: WindowSnapper
    let tracker: FrontmostAppTracker
    let settings: AppSettings

    init(snapper: WindowSnapper, tracker: FrontmostAppTracker, settings: AppSettings) {
        self.snapper = snapper
        self.tracker = tracker
        self.settings = settings
    }

    func expandedView(island: NotchViewModel?) -> AnyView {
        AnyView(WindowsView(module: self))
    }
}

/// Ein Fenster in der Liste (AX-Element + Anzeigedaten)
private struct WindowItem: Identifiable {
    let window: AXWindow
    let title: String
    var id: Int { window.identity }
}

private struct WindowsView: View {
    let module: WindowsModule
    @Environment(\.themeStyle) private var style
    @State private var items: [WindowItem] = []
    @State private var selectedID: Int?
    @State private var appName = ""
    @State private var appIcon: NSImage?
    @State private var granted = AccessibilityPermission.isGranted
    @State private var refreshToken = 0

    private var selected: WindowItem? { items.first { $0.id == selectedID } ?? items.first }

    var body: some View {
        Group {
            if !granted {
                PermissionHint { AccessibilityPermission.request() }
            } else if items.isEmpty {
                Label(appName.isEmpty ? String(localized: "Keine Fenster gefunden") : String(localized: "\(appName) hat keine offenen Fenster"),
                      systemImage: "macwindow")
                    .font(.subheadline)
                    .foregroundStyle(style.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: Tokens.Spacing.m) {
                    windowList
                        .frame(width: 190)
                    if let selected {
                        WindowActions(item: selected, module: module) { refreshToken += 1 }
                    }
                }
            }
        }
        .onAppear(perform: reload)
        .onChange(of: refreshToken) { reload() }
    }

    private var windowList: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
            HStack(spacing: Tokens.Spacing.xs) {
                if let appIcon {
                    Image(nsImage: appIcon).resizable().frame(width: 16, height: 16)
                }
                Text(appName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(style.primaryText)
                    .lineLimit(1)
            }
            .frame(height: 20)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(items) { item in
                        WindowRow(title: item.title, isSelected: item.id == selected?.id) {
                            selectedID = item.id
                        }
                    }
                }
            }
        }
    }

    private func reload() {
        granted = AccessibilityPermission.isGranted
        let app = module.tracker.lastApp
        appName = app?.localizedName ?? ""
        appIcon = app?.icon
        guard granted else { return }
        items = AXWindow.windows(of: app).map { WindowItem(window: $0, title: $0.title) }
        if selectedID == nil || !items.contains(where: { $0.id == selectedID }) { selectedID = items.first?.id }
    }
}

private struct WindowRow: View {
    let title: String
    let isSelected: Bool
    let select: () -> Void
    @Environment(\.themeStyle) private var style
    @State private var isHovering = false

    var body: some View {
        Text(title)
            .font(.caption)
            .lineLimit(1)
            .truncationMode(.middle)
            .foregroundStyle(isSelected ? style.primaryText : style.secondaryText)
            .padding(.horizontal, Tokens.Spacing.xs)
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous)
                    .fill(isSelected ? style.selectedFill : (isHovering ? style.hoverFill : .clear))
            }
            .contentShape(Rectangle())
            // Hovern wählt das Fenster aus – die Aktionen rechts gelten dann dafür
            .onHover { hovering in
                isHovering = hovering
                if hovering { select() }
            }
            .onTapGesture(perform: select)
    }
}

private struct WindowActions: View {
    let item: WindowItem
    let module: WindowsModule
    let changed: () -> Void
    @Environment(\.themeStyle) private var style
    @State private var hoveredLayout: String?

    private let quickLayouts: [SnapLayout] = [
        .leftHalf, .rightHalf, .maximize, .center, .leftThird, .centerThird, .rightThird,
        .leftTwoThirds, .rightTwoThirds, .topLeft, .topRight, .bottomLeft, .bottomRight,
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(40), spacing: Tokens.Spacing.xs), count: 7),
                      alignment: .leading, spacing: Tokens.Spacing.xs) {
                ForEach(quickLayouts + module.settings.customSnapZones.map(\.layout)) { layout in
                    Button {
                        module.snapper.apply(layout, to: item.window, gap: module.settings.snapGap)
                        changed()
                    } label: {
                        SnapTile(layout: layout, isHovered: hoveredLayout == layout.id, size: CGSize(width: 40, height: 26))
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveredLayout = $0 ? layout.id : (hoveredLayout == layout.id ? nil : hoveredLayout) }
                    .help(layout.title)
                }
            }
            HStack(spacing: Tokens.Spacing.xs) {
                ActionChip(symbol: "minus.magnifyingglass", title: String(localized: "Kleiner")) {
                    module.snapper.resize(item.window, by: -0.1); changed()
                }
                ActionChip(symbol: "plus.magnifyingglass", title: String(localized: "Größer")) {
                    module.snapper.resize(item.window, by: 0.1); changed()
                }
                ActionChip(symbol: "dot.squareshape", title: String(localized: "Zentrieren")) {
                    module.snapper.center(item.window); changed()
                }
                ActionChip(symbol: "arrow.uturn.backward", title: String(localized: "Zurück")) {
                    module.snapper.restore(item.window); changed()
                }
                .disabled(!module.snapper.canRestore(item.window))
                if NSScreen.screens.count > 1 {
                    ActionChip(symbol: "rectangle.on.rectangle", title: String(localized: "Bildschirm")) {
                        module.snapper.apply(.nextScreen, to: item.window, gap: module.settings.snapGap); changed()
                    }
                }
            }
        }
    }
}

private struct ActionChip: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @Environment(\.themeStyle) private var style
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(isEnabled ? style.primaryText : style.tertiaryText)
                .padding(.horizontal, Tokens.Spacing.xs)
                .frame(height: 24)
                .background(Capsule().fill(isHovering && isEnabled ? style.selectedFill : style.hoverFill))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

/// Hinweis, wenn das Recht „Bedienungshilfen“ fehlt.
struct PermissionHint: View {
    let request: () -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        HStack(spacing: Tokens.Spacing.m) {
            Image(systemName: "hand.raised")
                .font(.headline)
                .imageScale(.large)
                .foregroundStyle(style.tertiaryText)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text("Fenster anordnen braucht das Recht „Bedienungshilfen“.")
                    .font(.subheadline)
                    .foregroundStyle(style.primaryText)
                Text("Damit kann NotchCove Fenster anderer Apps verschieben. Sonst wird nichts gelesen.")
                    .font(.subheadline)
                    .foregroundStyle(style.secondaryText)
            }
            Spacer(minLength: 0)
            Button("Recht erteilen …", action: request)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
