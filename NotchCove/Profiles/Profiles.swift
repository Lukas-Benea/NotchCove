import Foundation
import Observation

/// Zeitplan für automatischen Profilwechsel. Wochentage wie `Calendar` (1 = Sonntag … 7 = Samstag).
nonisolated struct ProfileSchedule: Codable, Hashable {
    var weekdays: Set<Int>
    /// Minuten seit Mitternacht
    var startMinutes: Int
    var endMinutes: Int

    func matches(_ date: Date, calendar: Calendar = .current) -> Bool {
        let components = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = components.weekday else { return false }
        let minutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        if startMinutes <= endMinutes {
            return weekdays.contains(weekday) && minutes >= startMinutes && minutes < endMinutes
        }
        // über Mitternacht, z. B. 22:00–06:00: Start zählt zum Vortag
        let previous = weekday == 1 ? 7 : weekday - 1
        return (weekdays.contains(weekday) && minutes >= startMinutes) || (weekdays.contains(previous) && minutes < endMinutes)
    }
}

nonisolated struct NotchProfile: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var symbol: String
    /// Sichtbare Module in diesem Profil
    var modules: [String]
    var schedule: ProfileSchedule?

    static let templates: [NotchProfile] = [
        NotchProfile(name: String(localized: "Schule"), symbol: "graduationcap",
                     modules: ["overview", "calendar", "notes", "timer", "clipboard", "shelf", "windows"],
                     schedule: ProfileSchedule(weekdays: [2, 3, 4, 5, 6], startMinutes: 7 * 60 + 30, endMinutes: 15 * 60)),
        NotchProfile(name: String(localized: "Privat"), symbol: "house",
                     modules: ["overview", "music", "shelf", "clipboard", "bookmarks", "camera"], schedule: nil),
        NotchProfile(name: String(localized: "Fokus"), symbol: "moon",
                     modules: ["timer", "notes", "music"], schedule: nil),
    ]
}

nonisolated enum ProfileLogic {
    /// Erstes Profil, dessen Zeitplan jetzt passt.
    static func scheduledProfile(_ profiles: [NotchProfile], at date: Date, calendar: Calendar = .current) -> NotchProfile? {
        profiles.first { $0.schedule?.matches(date, calendar: calendar) == true }
    }

    static func format(minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}

/// Wechselt Profile automatisch nach Uhrzeit (nur wenn eingeschaltet und Zeitpläne existieren).
final class ProfileManager {
    private let settings: AppSettings
    private var task: Task<Void, Never>?

    init(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        update()
        observe({ [settings] in _ = (settings.profileAutoSwitch, settings.profiles) },
                onChange: { [weak self] in self?.update() })
    }

    private func update() {
        task?.cancel()
        task = nil
        guard settings.profileAutoSwitch, settings.profiles.contains(where: { $0.schedule != nil }) else { return }
        apply()
        task = Task { [weak self] in
            while !Task.isCancelled {
                // auf die nächste volle Minute warten
                let seconds = 60 - Double(Calendar.current.component(.second, from: .now))
                try? await Task.sleep(for: .seconds(seconds))
                self?.apply()
            }
        }
    }

    private func apply() {
        let id = ProfileLogic.scheduledProfile(settings.profiles, at: .now)?.id.uuidString ?? ""
        if settings.activeProfileID != id { settings.activeProfileID = id }
    }

    /// Manuelle Wahl schaltet den Automatikmodus aus.
    func select(_ profile: NotchProfile?) {
        settings.profileAutoSwitch = false
        settings.activeProfileID = profile?.id.uuidString ?? ""
    }
}
