import Foundation

/// Reihenfolge und An/Aus-Zustand der Module. Reine Logik, testbar.
struct ModuleLayout: Codable, Equatable {
    var order: [String]
    var disabled: Set<String>

    init(order: [String] = [], disabled: Set<String> = []) {
        self.order = order
        self.disabled = disabled
    }

    func isEnabled(_ id: String) -> Bool { !disabled.contains(id) }

    /// Unbekannte IDs entfernen, neue Module hinten anhängen.
    func normalized(known: [(id: String, enabledByDefault: Bool)]) -> ModuleLayout {
        let knownIDs = known.map(\.id)
        var result = ModuleLayout(
            order: order.filter(knownIDs.contains).uniqued(),
            disabled: disabled.intersection(knownIDs)
        )
        for module in known where !result.order.contains(module.id) {
            result.order.append(module.id)
            if !module.enabledByDefault { result.disabled.insert(module.id) }
        }
        return result
    }

    mutating func setEnabled(_ enabled: Bool, for id: String) {
        if enabled { disabled.remove(id) } else { disabled.insert(id) }
    }

    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { order[$0] }
        var remaining = order
        for index in source.sorted(by: >) { remaining.remove(at: index) }
        let insertAt = destination - source.filter { $0 < destination }.count
        remaining.insert(contentsOf: moving, at: max(0, min(insertAt, remaining.count)))
        order = remaining
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
