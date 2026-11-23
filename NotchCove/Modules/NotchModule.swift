import SwiftUI

/// Einheitliches Protokoll für alle Funktionen der Insel.
///
/// Ob ein Modul aktiv ist und an welcher Stelle es steht, verwaltet die
/// `ModuleRegistry` (`isEnabled(_:)`, Reihenfolge per Drag in den Einstellungen).
protocol NotchModule: AnyObject {
    var id: String { get }
    var title: String { get }
    /// SF-Symbol-Name
    var icon: String { get }
    /// Beim ersten Start aktiv?
    var isEnabledByDefault: Bool { get }

    /// Kleine Live-Anzeige in der geschlossenen Notch (z. B. Musik, Timer). `nil` = keine.
    var compactView: AnyView? { get }
    /// Inhalt im ausgeklappten Zustand. `island` ist `nil` in Vorschauen (Einstellungen).
    func expandedView(island: NotchViewModel?) -> AnyView
    /// Eigener Bereich in den Einstellungen. `nil` = keiner.
    func settingsView() -> AnyView?

    /// Monitore/Timer nur starten, wenn das Modul eingeschaltet ist (Akku).
    func activate()
    func deactivate()

    /// Tastatur, während die Insel Eingaben annimmt. `true` = verarbeitet.
    func handleKey(_ event: NSEvent, island: NotchViewModel) -> Bool

    /// Waagrechter Zwei-Finger-Wisch in der offenen Insel (+1 = nach links/weiter, −1 = zurück)
    func handleHorizontalSwipe(_ direction: Int) -> Bool

    /// Hat waagrecht scrollbare Inhalte (Ablage, Verlauf …) – dann wechselt ein Wisch nie das Modul.
    var usesHorizontalScrolling: Bool { get }
}

extension NotchModule {
    var isEnabledByDefault: Bool { true }
    var compactView: AnyView? { nil }
    func settingsView() -> AnyView? { nil }
    func activate() {}
    func deactivate() {}
    func handleKey(_ event: NSEvent, island: NotchViewModel) -> Bool { false }
    func handleHorizontalSwipe(_ direction: Int) -> Bool { false }
    var usesHorizontalScrolling: Bool { false }
}
