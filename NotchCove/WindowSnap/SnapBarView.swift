import SwiftUI

/// Kachel-Leiste, die beim Ziehen eines Fensters an die Notch erscheint.
struct SnapBarView: View {
    let island: NotchViewModel
    @Environment(\.themeStyle) private var style

    private var rows: [[SnapLayout]] {
        var rows = SnapLayout.groups
        let custom = AppModel.shared.settings.customSnapZones.map(\.layout)
        rows[2] += custom
        if NSScreen.screens.count > 1 { rows[2].append(.nextScreen) }
        return rows
    }

    private var hoveredTitle: String? {
        guard let id = island.hoveredSnapLayoutID else { return nil }
        return rows.joined().first { $0.id == id }?.title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(hoveredTitle ?? String(localized: "Über einer Kachel loslassen"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(hoveredTitle == nil ? style.secondaryText : style.primaryText)
                .frame(height: 14)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 6) {
                    ForEach(row) { layout in
                        SnapTile(layout: layout, isHovered: island.hoveredSnapLayoutID == layout.id)
                            .background {
                                GeometryReader { proxy in
                                    Color.clear.preference(key: SnapTileFramesKey.self,
                                                           value: [layout.id: proxy.frame(in: .global)])
                                }
                            }
                    }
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

private struct SnapTileFramesKey: PreferenceKey {
    nonisolated(unsafe) static var defaultValue: [String: CGRect] = [:]
    nonisolated static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Kleiner Bildschirm mit markiertem Zielbereich.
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
            } else {
                Image(systemName: "rectangle.on.rectangle")
                    .font(.caption)
                    .foregroundStyle(isHovered ? style.accent : style.secondaryText)
                    .frame(width: size.width, height: size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(outer.strokeBorder(isHovered ? style.accent : style.separator.opacity(2.5), lineWidth: isHovered ? 1.5 : 1))
        .scaleEffect(isHovered ? 1.08 : 1)
        .animation(Tokens.Motion.hover, value: isHovered)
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
