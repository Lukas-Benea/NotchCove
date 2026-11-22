import AppKit
import AVFoundation
import EventKit
import ServiceManagement
import SwiftUI

/// Kurze Einführung beim ersten Start: was NotchCove kann und welche Rechte wofür gebraucht werden.
/// Alle Rechte sind optional.
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    static let shared = OnboardingWindowController()

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 520),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentViewController = NSHostingController(rootView: OnboardingView(settings: AppModel.shared.settings) {
            OnboardingWindowController.shared.finish()
        })
        window.delegate = self
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.setActivationPolicy(.regular)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    fileprivate func finish() {
        AppModel.shared.settings.onboardingCompleted = true
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        AppModel.shared.settings.onboardingCompleted = true
        if !(SettingsWindowController.shared.window?.isVisible ?? false) { NSApp.setActivationPolicy(.accessory) }
    }
}

struct OnboardingView: View {
    @Bindable var settings: AppSettings
    let finish: () -> Void
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case 0: WelcomePage()
                case 1: PermissionsPage(settings: settings)
                default: ReadyPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)

            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<3) { index in
                        Circle()
                            .fill(index == page ? Color.primary : Color.primary.opacity(0.2))
                            .frame(width: 6, height: 6)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Seite \(page + 1) von 3")
                Spacer()
                if page > 0 {
                    Button("Zurück") { withAnimation { page -= 1 } }
                }
                Button(page == 2 ? String(localized: "Los geht's") : String(localized: "Weiter")) {
                    if page == 2 { finish() } else { withAnimation { page += 1 } }
                }
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(Tokens.Spacing.l)
        }
        .frame(width: 620, height: 520)
    }
}

private struct WelcomePage: View {
    var body: some View {
        VStack(spacing: Tokens.Spacing.m) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
            Text("Willkommen bei \(AppInfo.name)")
                .font(.largeTitle.weight(.semibold))
            Text("Deine Notch wird zur Insel: Ablage, Zwischenablage, Fenster anordnen, Musik, Kalender, Timer und mehr – genau dort, wo du ohnehin hinschaust.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
        }
        .padding(.top, Tokens.Spacing.l)
    }
}

private struct PermissionsPage: View {
    @Bindable var settings: AppSettings
    @State private var accessibility = AccessibilityPermission.isGranted
    @State private var calendar = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    @State private var camera = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text("Rechte – alle optional")
                    .font(.title2.weight(.semibold))
                Text("Erteile nur, was du brauchst. Alles andere funktioniert trotzdem, und du kannst es jederzeit später nachholen.")
                    .foregroundStyle(.secondary)
            }
            PermissionRow(symbol: "hand.raised", title: String(localized: "Bedienungshilfen"),
                          detail: String(localized: "Für Window Snap, direktes Einfügen aus der Zwischenablage und den HUD-Ersatz."),
                          granted: accessibility) {
                AccessibilityPermission.request()
            }
            PermissionRow(symbol: "calendar", title: String(localized: "Kalender & Erinnerungen"),
                          detail: String(localized: "Zeigt deine nächsten Termine und fällige Erinnerungen in der Insel."),
                          granted: calendar) {
                Task {
                    await AppModel.shared.calendar.requestAccess()
                    calendar = EKEventStore.authorizationStatus(for: .event) == .fullAccess
                }
            }
            PermissionRow(symbol: "camera", title: String(localized: "Kamera"),
                          detail: String(localized: "Nur für den Kamera-Spiegel. Es wird nie etwas aufgenommen."),
                          granted: camera) {
                Task { camera = await AVCaptureDevice.requestAccess(for: .video) }
            }
            Toggle(isOn: $launchAtLogin) {
                Label("Beim Anmelden starten", systemImage: "power")
            }
            .toggleStyle(.switch)
            .onChange(of: launchAtLogin) { _, on in
                try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
            }
        }
        .padding(.horizontal, 48)
        .padding(.top, Tokens.Spacing.l)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibility = AccessibilityPermission.isGranted
        }
    }
}

private struct PermissionRow: View {
    let symbol: String
    let title: String
    let detail: String
    let granted: Bool
    let request: () -> Void

    var body: some View {
        HStack(spacing: Tokens.Spacing.m) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
                    .accessibilityLabel("\(title) erlaubt")
            } else {
                Button("Erlauben …", action: request)
            }
        }
        .padding(Tokens.Spacing.s)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(.quaternary.opacity(0.5)))
    }
}

private struct ReadyPage: View {
    var body: some View {
        VStack(spacing: Tokens.Spacing.l) {
            Image(systemName: "cursorarrow.motionlines")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("Fahr mit der Maus über die Notch")
                .font(.largeTitle.weight(.semibold))
            VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
                Tip(symbol: "tray.and.arrow.down", text: String(localized: "Dateien auf die Notch ziehen – Ablage, AirDrop, Teilen, Aktionen"))
                Tip(symbol: "command", text: String(localized: "⇧⌘V öffnet die Zwischenablage"))
                Tip(symbol: "rectangle.split.2x1", text: String(localized: "Fenster zur Notch ziehen und kurz halten zum Anordnen"))
                Tip(symbol: "gearshape", text: String(localized: "Einstellungen über das Zahnrad in der Insel oder die Menüleiste"))
            }
        }
    }
}

private struct Tip: View {
    let symbol: String
    let text: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.title3)
            .foregroundStyle(.secondary)
    }
}
