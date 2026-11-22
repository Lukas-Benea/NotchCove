import Observation
import SwiftUI

/// Kleine Anzeige links und rechts der geschlossenen Notch (wie die Dynamic Island).
struct LiveActivity: Identifiable {
    enum Priority: Int, Comparable {
        case music = 10
        case download = 15
        case timer = 20
        case event = 50 // Laden, AirPods verbunden …
        case hud = 100

        static func < (lhs: Priority, rhs: Priority) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    var id: String
    var priority: Priority
    var leading: AnyView
    var trailing: AnyView
    var expiresAt: Date?
}

/// Sammelt alle Live Activities; angezeigt wird jeweils die wichtigste.
@Observable
final class LiveActivityCenter {
    private(set) var activities: [String: LiveActivity] = [:]
    @ObservationIgnored private var expiryTasks: [String: Task<Void, Never>] = [:]
    /// Breite eines „Flügels“ neben der Notch
    static let wingWidth: CGFloat = 42

    var isEnabled = true

    var current: LiveActivity? {
        guard isEnabled else { return activities.values.filter { $0.priority == .hud }.first }
        return LiveActivityLogic.mostImportant(Array(activities.values), now: .now)
    }

    func set(_ activity: LiveActivity) {
        activities[activity.id] = activity
    }

    func remove(_ id: String) {
        expiryTasks[id]?.cancel()
        expiryTasks[id] = nil
        activities[id] = nil
    }

    /// Kurz einblenden (Laden, AirPods, HUD …), danach automatisch entfernen.
    func flash(_ activity: LiveActivity, for duration: TimeInterval) {
        var activity = activity
        activity.expiresAt = .now.addingTimeInterval(duration)
        activities[activity.id] = activity
        expiryTasks[activity.id]?.cancel()
        expiryTasks[activity.id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.activities[activity.id] = nil
        }
    }
}

nonisolated enum LiveActivityLogic {
    struct Candidate {
        var id: String
        var priority: Int
        var expiresAt: Date?
    }

    /// Höchste Priorität gewinnt; abgelaufene zählen nicht. Bei Gleichstand: zuletzt ablaufende zuerst.
    static func mostImportantID(_ candidates: [Candidate], now: Date) -> String? {
        candidates
            .filter { ($0.expiresAt ?? .distantFuture) > now }
            .max { a, b in
                if a.priority != b.priority { return a.priority < b.priority }
                return (a.expiresAt ?? .distantFuture) < (b.expiresAt ?? .distantFuture)
            }?.id
    }
}

extension LiveActivityLogic {
    @MainActor
    static func mostImportant(_ activities: [LiveActivity], now: Date) -> LiveActivity? {
        let id = mostImportantID(activities.map { Candidate(id: $0.id, priority: $0.priority.rawValue, expiresAt: $0.expiresAt) },
                                 now: now)
        return activities.first { $0.id == id }
    }
}
