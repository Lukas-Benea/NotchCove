import SwiftUI

/// Kachel-Leiste, die beim Ziehen eines Fensters an die Notch erscheint – Layouts wie bei Windows 11.
struct SnapBarView: View {
    let island: NotchViewModel
    @Environment(\.themeStyle) private var style

    private var groups: [SnapLayoutGroup] {
        SnapLayoutGroup.barGroups(custom: AppModel.shared.settings.customSnapZones)
    }

    private var hoveredTitle: String? {
        guard let id = island.hoveredSnapLayoutID else { return nil }
        return groups.flatMap(\.zones).first { $0.id == id }?.title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
            Text(hoveredTitle ?? String(localized: "Über einer Kachel loslassen"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(hoveredTitle == nil ? style.secondaryText : style.primaryText)
                .frame(height: 14)
            HStack(spacing: Tokens.Spacing.s) {
                ForEach(groups) { group in
                    SnapLayoutCard(group: group, hoveredZoneID: island.hoveredSnapLayoutID,
                                   size: CGSize(width: 84, height: 56), reportsFrames: true)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onPreferenceChange(SnapTileFramesKey.self) { frames in
            MainActor.assumeIsolated { island.snapTileFrames = frames }
        }
    }
}

struct SnapTileFramesKey: PreferenceKey {
    nonisolated(unsafe) static var defaultValue: [String: CGRect] = [:]
    nonisolated static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Eine Layout-Karte: kleiner Bildschirm, darin die Zonen. Jede Zone ist ein eigenes Ziel.
struct SnapLayoutCard: View {
    let group: SnapLayoutGroup
    let hoveredZoneID: String?
    var size = CGSize(width: 84, height: 56)
    /// In der Leiste melden die Zonen ihre Lage (für den Treffer-Test beim Ziehen)
    var reportsFrames = false
    /// Im Fenster-Tab: Klick auf eine Zone
    var onSelect: ((SnapLayout) -> Void)? = nil
    var onHover: ((String?) -> Void)? = nil

    @Environment(\.themeStyle) private var style
    private let inset: CGFloat = 4
    private let gap: CGFloat = 3

    var body: some View {
        let outer = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let isActive = group.zones.contains { $0.id == hoveredZoneID }
        ZStack(alignment: .topLeading) {
            outer.fill(style.hoverFill)
            ForEach(group.zones) { zone in
                if let unit = zone.unitRect {
                    zoneView(zone, unit: unit)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(outer.strokeBorder(isActive ? style.accent.opacity(0.6) : style.separator.opacity(2.5), lineWidth: 1))
        .scaleEffect(isActive ? 1.04 : 1)
        .animation(Tokens.Motion.hover, value: isActive)
    }

    private func zoneView(_ zone: SnapLayout, unit: UnitRect) -> some View {
        let innerWidth = size.width - inset * 2, innerHeight = size.height - inset * 2
        let width = max(4, innerWidth * unit.width - gap)
        let height = max(4, innerHeight * unit.height - gap)
        let isHovered = zone.id == hoveredZoneID
        return RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(isHovered ? style.accent : style.secondaryText.opacity(0.45))
            .frame(width: width, height: height)
            .background {
                if reportsFrames {
                    GeometryReader { proxy in
                        Color.clear.preference(key: SnapTileFramesKey.self, value: [zone.id: proxy.frame(in: .global)])
                    }
                }
            }
            .contentShape(Rectangle())
            .onHover { onHover?($0 ? zone.id : nil) }
            .onTapGesture { onSelect?(zone) }
            .help(zone.title)
            .accessibilityLabel(zone.title)
            .accessibilityAddTraits(.isButton)
            .offset(x: inset + innerWidth * unit.x + gap / 2, y: inset + innerHeight * unit.y + gap / 2)
            .animation(Tokens.Motion.hover, value: isHovered)
    }
}

/// Kleiner Bildschirm mit markiertem Zielbereich (Einstellungen: eigene Zonen).
struct SnapTile: View {
    let layout: SnapLayout
    let isHovered: Bool
    var size = CGSize(width: 44, height: 26)
    @Environment(\.themeStyle) private var style

    var body: some View {
        let outer = RoundedRectangle(cornerRadius: 5, style: .continuous)
        ZStack(alignment: .topLeading) {
            outer.fill(style.hoverFill)
            if let unit = layout.unitRect {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(isHovered ? style.accent : style.secondaryText.opacity(0.55))
                    .frame(width: max(4, (size.width - 6) * unit.width - 2), height: max(4, (size.height - 6) * unit.height - 2))
                    .offset(x: 3 + (size.width - 6) * unit.x + 1, y: 3 + (size.height - 6) * unit.y + 1)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(outer.strokeBorder(isHovered ? style.accent : style.separator.opacity(2.5), lineWidth: isHovered ? 1.5 : 1))
        .accessibilityLabel(layout.title)
    }
}

/// Halbtransparente Vorschau des Zielbereichs auf dem Bildschirm.
final class SnapPreviewWindow {
    private let panel: NSPanel
    private var isVisible = false

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.contentView = NSHostingView(rootView: SnapPreviewShape())
    }

    func show(_ frame: CGRect) {
        let inset = frame.insetBy(dx: 4, dy: 4)
        if isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.15
                panel.animator().setFrame(inset, display: true)
            }
        } else {
            panel.setFrame(inset, display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            panel.animator().alphaValue = 1
            isVisible = true
        }
    }

    func hide() {
        guard isVisible else { return }
        isVisible = false
        panel.orderOut(nil)
    }
}

private struct SnapPreviewShape: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.accentColor.opacity(0.16))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 2))
            .background(VisualEffectBackground(material: .hudWindow).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).opacity(0.5))
    }
}
