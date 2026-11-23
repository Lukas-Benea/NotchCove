import AppKit
import SwiftUI

/// Ein Panel + ViewModel für einen Bildschirm.
final class NotchWindowController {
    let viewModel: NotchViewModel
    private let panel: NotchPanel
    private let settings: AppSettings

    init(screen: NSScreen, settings: AppSettings, modules: ModuleRegistry) {
        self.settings = settings
        viewModel = NotchViewModel(
            screenID: screen.uuidString,
            notch: NotchGeometry.notch(for: screen.metrics),
            settings: settings
        )
        panel = NotchPanel(contentRect: .zero)

        let root = NotchView(viewModel: viewModel, settings: settings, modules: modules)
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        panel.contentView = hosting

        viewModel.hostView = hosting
        viewModel.onInteractiveRectChange = { [weak self] in
            self?.updateMouseHandling(at: NSEvent.mouseLocation)
        }
        viewModel.onHorizontalSwipe = { [weak self, modules] direction in
            guard let self else { return }
            let enabled = modules.visibleModules(profile: self.settings.activeProfile)
            let module = enabled.first { $0.id == self.viewModel.selectedModuleID } ?? enabled.first
            if module?.handleHorizontalSwipe(direction) == true { return }
            // Modul per Wisch wechseln nur im Minimal-Modus und nie, wenn das Modul selbst waagrecht scrollt
            guard self.settings.minimalMode, module?.usesHorizontalScrolling != true, !enabled.isEmpty else { return }
            let index = enabled.firstIndex { $0.id == module?.id } ?? 0
            let next = (index + direction + enabled.count) % enabled.count
            withAnimation(.easeInOut(duration: 0.18)) { self.viewModel.selectedModuleID = enabled[next].id }
        }
        viewModel.onKeyboardChange = { [weak self] wants in
            self?.setKeyboard(wants)
        }
        layout(on: screen)
    }

    /// Das Panel nimmt nur kurz Tastatureingaben an (Leertaste, Umbenennen …)
    /// und gibt den Fokus danach wieder an die vorherige App zurück.
    private func setKeyboard(_ wants: Bool) {
        if wants {
            panel.allowsKey = true
            panel.makeKey()
        } else {
            panel.allowsKey = false
            if panel.isKeyWindow {
                panel.resignKey()
                panel.orderOut(nil)
                panel.orderFrontRegardless()
            }
        }
    }

    /// Tastendruck im eigenen Panel → an das aktive Modul weitergeben.
    func keyDown(_ event: NSEvent, modules: ModuleRegistry) -> Bool {
        guard event.window === panel else { return false }
        let enabled = modules.visibleModules(profile: self.settings.activeProfile)
        let module = enabled.first { $0.id == viewModel.selectedModuleID } ?? enabled.first
        return viewModel.keyDown(event, module: module)
    }

    func contains(_ point: CGPoint) -> Bool {
        panel.frame.contains(point)
    }

    var screenID: String { viewModel.screenID }

    func layout(on screen: NSScreen) {
        let notch = NotchGeometry.notch(for: screen.metrics)
        let alignment = NotchGeometry.alignment(for: settings.floatingPosition, hasPhysicalNotch: notch.isPhysical)
        let openSize = NotchGeometry.openSize(width: settings.openWidth, height: settings.openHeight, notch: notch.size)
        let frame = NotchGeometry.panelFrame(screen: screen.frame, openSize: openSize, alignment: alignment)

        viewModel.update(notch: notch, alignment: alignment, panelFrame: frame)
        panel.setFrame(frame, display: true)
        panel.sharingType = settings.hideFromScreenCapture ? .none : .readOnly
        panel.orderFrontRegardless()
        updateMouseHandling(at: NSEvent.mouseLocation)
    }

    func applyPrivacy() {
        panel.sharingType = settings.hideFromScreenCapture ? .none : .readOnly
    }

    // MARK: Ereignisse vom Koordinator

    func mouseMoved(to point: CGPoint) {
        viewModel.mouseMoved(to: point)
        updateMouseHandling(at: point)
    }

    func mouseDown(at point: CGPoint) {
        viewModel.mouseDown(at: point)
    }

    func scrolled(_ event: NSEvent, at point: CGPoint) {
        viewModel.scrolled(event, at: point)
    }

    /// Klicks außerhalb der sichtbaren Form gehen an die Apps darunter.
    private func updateMouseHandling(at point: CGPoint) {
        let inside = viewModel.hoverZone(for: viewModel.state).contains(point)
        if panel.ignoresMouseEvents == inside {
            panel.ignoresMouseEvents = !inside
        }
    }

    func tearDown() {
        viewModel.close()
        panel.orderOut(nil)
        panel.close()
    }
}
