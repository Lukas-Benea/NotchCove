import Foundation
import Observation

/// Alle Module, ihre Reihenfolge und ob sie eingeschaltet sind.
@Observable
final class ModuleRegistry {
    @ObservationIgnored let all: [any NotchModule]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let activatesModules: Bool
    private static let key = AppSettings.Key.moduleLayout.rawValue

    private(set) var layout: ModuleLayout {
        didSet {
            persist()
            syncActivation(old: oldValue)
        }
    }

    /// `activate: false` für Vorschauen – dann starten keine Monitore oder Prozesse.
    init(modules: [any NotchModule], defaults: UserDefaults = .standard, activate: Bool = true) {
        self.activatesModules = activate
        all = modules
        self.defaults = defaults
        let stored = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(ModuleLayout.self, from: $0) }
        layout = (stored ?? ModuleLayout()).normalized(known: modules.map { ($0.id, $0.isEnabledByDefault) })
        if activate { enabledModules.forEach { $0.activate() } }
    }

    /// Alle Module in der eingestellten Reihenfolge
    var ordered: [any NotchModule] {
        layout.order.compactMap { id in all.first { $0.id == id } }
    }

    /// Nur eingeschaltete Module, in Reihenfolge
    var enabledModules: [any NotchModule] {
        ordered.filter { layout.isEnabled($0.id) }
    }

    /// Module, die in der Insel als Tabs erscheinen: eingeschaltet und im aktiven Profil.
    func visibleModules(profile: NotchProfile?) -> [any NotchModule] {
        guard let profile else { return enabledModules }
        let allowed = Set(profile.modules)
        let visible = enabledModules.filter { allowed.contains($0.id) }
        return visible.isEmpty ? enabledModules : visible
    }

    func module(withID id: String?) -> (any NotchModule)? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    func isEnabled(_ id: String) -> Bool { layout.isEnabled(id) }

    func setEnabled(_ enabled: Bool, for id: String) {
        layout.setEnabled(enabled, for: id)
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        layout.move(fromOffsets: source, toOffset: destination)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(layout) {
            defaults.set(data, forKey: Self.key)
        }
    }

    private func syncActivation(old: ModuleLayout) {
        guard activatesModules else { return }
        for module in all {
            let was = old.isEnabled(module.id), now = layout.isEnabled(module.id)
            if was != now { now ? module.activate() : module.deactivate() }
        }
    }
}
