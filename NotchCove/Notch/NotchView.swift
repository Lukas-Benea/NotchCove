import SwiftUI

/// Wurzel-Ansicht im Panel. Das Panel ist so groß wie der geöffnete Zustand;
/// nur die Form darin animiert.
struct NotchView: View {
    let viewModel: NotchViewModel
    let settings: AppSettings
    let modules: ModuleRegistry

    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let style = ThemeStyle.resolve(settings.theme, accent: settings.accent, system: systemScheme)
        let isOpen = viewModel.state == .opened
        let shape = isOpen ? NotchShape.open : NotchShape.closed
        let size = viewModel.islandSize

        ZStack(alignment: .top) {
            IslandBackground(style: style, shape: shape, isOpen: isOpen, opacity: settings.backgroundOpacity)

            if !isOpen, let activity = AppModel.shared.liveActivities.current {
                // Live Activity: links und rechts neben der Notch
                HStack(spacing: 0) {
                    activity.leading
                        .frame(width: LiveActivityCenter.wingWidth)
                    Spacer(minLength: viewModel.notch.size.width)
                    activity.trailing
                        .frame(width: LiveActivityCenter.wingWidth)
                }
                .padding(.horizontal, Tokens.Radius.closedTop)
                .frame(height: viewModel.notch.size.height)
                .environment(\.colorScheme, .dark)
                .transition(.opacity.animation(.easeOut(duration: 0.2).delay(0.1)))
                .id(activity.id)
            }

            if isOpen {
                IslandContent(
                    modules: modules,
                    selectedID: Binding(
                        get: { viewModel.selectedModuleID },
                        set: { viewModel.selectedModuleID = $0 }
                    ),
                    notchWidth: viewModel.notch.size.width,
                    headerHeight: viewModel.headerHeight,
                    island: viewModel,
                    onSettings: {
                        viewModel.close()
                        SettingsWindowController.shared.show()
                    }
                )
                .transition(.asymmetric(
                    insertion: .opacity
                        .combined(with: .scale(scale: 0.97, anchor: .top))
                        .animation(.easeOut(duration: 0.22).delay(Tokens.Motion.contentDelay)),
                    removal: .opacity.animation(.easeIn(duration: 0.08))
                ))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .shadow(color: .black.opacity(isOpen ? Tokens.Opacity.shadow : 0), radius: 12, y: 4)
        .padding(.horizontal, Tokens.Size.shadowPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlignment)
        .environment(\.themeStyle, style)
        .environment(\.colorScheme, isOpen ? style.colorScheme : .dark)
        .tint(style.accent)
        .animation(Tokens.Motion.island(settings.animationStyle, reduceMotion: reduceMotion), value: viewModel.state)
        .animation(Tokens.Motion.island(settings.animationStyle, reduceMotion: reduceMotion), value: size)
        .ignoresSafeArea()
    }

    private var frameAlignment: Alignment {
        switch viewModel.alignment {
        case .center: .top
        case .leading: .topLeading
        case .trailing: .topTrailing
        }
    }
}

// MARK: - Inhalt im geöffneten Zustand

struct IslandContent: View {
    let modules: ModuleRegistry
    @Binding var selectedID: String?
    let notchWidth: CGFloat
    let headerHeight: CGFloat
    var island: NotchViewModel? = nil
    var onSettings: () -> Void = {}

    @Environment(\.themeStyle) private var style

    private var dropTargets: [DropTarget] {
        DropTarget.current(settings: AppModel.shared.settings, shelfEnabled: modules.isEnabled(ShelfModule.moduleID),
                           dragged: island?.isDropMode == true ? DropTarget.currentDragInputs() : nil)
    }

    private var visible: [any NotchModule] {
        modules.visibleModules(profile: AppModel.shared.settings.activeProfile)
    }

    private var selected: (any NotchModule)? {
        visible.first { $0.id == selectedID } ?? visible.first
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: headerHeight)

            Group {
                if island?.isDropMode == true, !dropTargets.isEmpty {
                    DropZonesView(targets: dropTargets, island: island)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else if let island, island.isSnapMode {
                    SnapBarView(island: island)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else if let island, let pending = island.pendingActions {
                    ActionPickerView(pending: pending, island: island)
                        .transition(.opacity)
                } else if let selected {
                    selected.expandedView(island: island)
                        .id(selected.id)
                        .transition(.opacity)
                } else {
                    Text("Keine Module aktiv")
                        .font(.subheadline)
                        .foregroundStyle(style.secondaryText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.top, Tokens.Spacing.s)
            .padding(.bottom, Tokens.Spacing.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeInOut(duration: 0.18), value: island?.isDropMode)
        }
        .padding(.horizontal, Tokens.Radius.openTop + Tokens.Spacing.m)
        .overlay(alignment: .bottom) {
            if let message = island?.message {
                IslandMessageView(message: message)
                    .padding(.bottom, Tokens.Spacing.s)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(message.id)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: island?.message)
    }

    @ViewBuilder private var header: some View {
        if AppModel.shared.settings.minimalMode {
            // Minimal-Modus: nur der Name des Moduls; Wechsel per Zwei-Finger-Wisch
            HStack {
                Text(selected?.title ?? "")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(style.secondaryText)
                Spacer(minLength: notchWidth + Tokens.Spacing.l)
                IslandIconButton(systemImage: "gearshape", label: String(localized: "Einstellungen"), isSelected: false, action: onSettings)
            }
        } else {
            tabHeader
        }
    }

    private var tabHeader: some View {
        GeometryReader { proxy in
            let layout = HeaderLayout.split(count: visible.count, width: proxy.size.width, notchWidth: notchWidth)
            let left = Array(visible.prefix(layout.left))
            let right = Array(visible.dropFirst(layout.left).prefix(layout.right))
            let overflow = Array(visible.dropFirst(layout.left + layout.right))
            HStack(spacing: Tokens.Spacing.xxs) {
                ForEach(left, id: \.id) { tabButton($0) }
                // Platz für die physische Notch freihalten
                Spacer(minLength: notchWidth + Tokens.Spacing.l)
                ForEach(right, id: \.id) { tabButton($0) }
                if !overflow.isEmpty {
                    Menu {
                        ForEach(overflow, id: \.id) { module in
                            Button {
                                selectedID = module.id
                            } label: {
                                Label(module.title, systemImage: module.icon)
                            }
                        }
                    } label: {
                        Image(systemName: overflow.contains { $0.id == selected?.id } ? "ellipsis.circle.fill" : "ellipsis.circle")
                            .font(.body.weight(.medium))
                            .foregroundStyle(style.secondaryText)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .frame(width: Tokens.Size.iconButton, height: Tokens.Size.iconButton)
                    .help("Weitere Module")
                    .accessibilityLabel("Weitere Module")
                }
                IslandIconButton(systemImage: "gearshape", label: String(localized: "Einstellungen"), isSelected: false, action: onSettings)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func tabButton(_ module: any NotchModule) -> some View {
        IslandIconButton(systemImage: module.icon, label: module.title, isSelected: module.id == selected?.id) {
            withAnimation(.easeInOut(duration: 0.15)) { selectedID = module.id }
        }
    }
}

/// Verteilt die Modul-Tabs links und rechts der Notch; was nicht passt, kommt ins „…“-Menü.
nonisolated enum HeaderLayout {
    static let slot: CGFloat = 32 // Knopf 28 + Abstand 4

    static func split(count: Int, width: CGFloat, notchWidth: CGFloat) -> (left: Int, right: Int) {
        let side = max(0, (width - notchWidth - 24) / 2)
        let perSide = Int(side / slot)
        let leftCapacity = perSide
        let rightCapacity = max(0, perSide - 1) // Zahnrad rechts
        if count <= leftCapacity + rightCapacity {
            let left = min(count, leftCapacity)
            return (left, count - left)
        }
        // Überlauf: rechts ein Platz für „…“
        return (leftCapacity, max(0, rightCapacity - 1))
    }
}

/// Runder Icon-Knopf für die Kopfzeile der Insel.
struct IslandIconButton: View {
    let systemImage: String
    let label: String
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.themeStyle) private var style
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(isSelected ? style.primaryText : style.secondaryText)
                .frame(width: Tokens.Size.iconButton, height: Tokens.Size.iconButton)
                .background {
                    RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous)
                        .fill(isSelected ? style.selectedFill : (isHovering ? style.hoverFill : .clear))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Tokens.Motion.hover) { isHovering = hovering }
        }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Kurze Meldung unten in der Insel.
private struct IslandMessageView: View {
    let message: IslandMessage
    @Environment(\.themeStyle) private var style

    var body: some View {
        Label(message.text, systemImage: message.symbol)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(style.primaryText)
            .padding(.horizontal, Tokens.Spacing.s)
            .padding(.vertical, Tokens.Spacing.xs)
            .background(Capsule().fill(style.colorScheme == .dark ? Color(hex: 0x2C2C2E) : Color.white))
            .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
            .accessibilityAddTraits(.isStaticText)
    }
}
