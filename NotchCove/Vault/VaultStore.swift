import AppKit
import LocalAuthentication
import Observation
import Security

/// Wo Einträge liegen. Echt: Schlüsselbund. Tests/Vorschau: im Speicher.
protocol VaultStorage {
    func loadAll() throws -> [VaultItem]
    func save(_ item: VaultItem) throws
    func delete(_ id: UUID) throws
}

/// Jeder Eintrag ist ein eigenes „Generisches Passwort“ im Anmelde-Schlüsselbund des Macs.
/// Der Schlüsselbund verschlüsselt die Daten; NotchCove legt nichts unverschlüsselt ab.
struct KeychainVaultStorage: VaultStorage {
    let service: String

    enum KeychainError: LocalizedError {
        case status(OSStatus)
        var errorDescription: String? {
            if case .status(let status) = self {
                return (SecCopyErrorMessageString(status, nil) as String?) ?? "Schlüsselbund-Fehler \(status)"
            }
            return nil
        }
    }

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
    }

    func loadAll() throws -> [VaultItem] {
        // Der Datei-Schlüsselbund liefert Daten nur für einzelne Einträge:
        // erst alle Konten (IDs) holen, dann jeden Eintrag einzeln laden.
        var query = baseQuery
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw KeychainError.status(status) }
        let accounts = ((result as? [[String: Any]]) ?? []).compactMap { $0[kSecAttrAccount as String] as? String }
        return try accounts.compactMap { account in
            var single = baseQuery
            single[kSecAttrAccount as String] = account
            single[kSecReturnData as String] = true
            single[kSecMatchLimit as String] = kSecMatchLimitOne
            var data: CFTypeRef?
            let status = SecItemCopyMatching(single as CFDictionary, &data)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = data as? Data else { throw KeychainError.status(status) }
            return try? JSONDecoder().decode(VaultItem.self, from: data)
        }
    }

    func save(_ item: VaultItem) throws {
        let data = try JSONEncoder().encode(item)
        var query = baseQuery
        query[kSecAttrAccount as String] = item.id.uuidString
        let attributes: [String: Any] = [kSecValueData as String: data, kSecAttrLabel as String: "NotchCove: \(item.title)"]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            query.merge(attributes) { $1 }
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            let added = SecItemAdd(query as CFDictionary, nil)
            guard added == errSecSuccess else { throw KeychainError.status(added) }
        } else if status != errSecSuccess {
            throw KeychainError.status(status)
        }
    }

    func delete(_ id: UUID) throws {
        var query = baseQuery
        query[kSecAttrAccount as String] = id.uuidString
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError.status(status) }
    }

    /// Nur für Tests: alle Einträge dieses Dienstes löschen
    func deleteAll() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

final class InMemoryVaultStorage: VaultStorage {
    var items: [UUID: VaultItem] = [:]
    init(_ items: [VaultItem] = []) { items.forEach { self.items[$0.id] = $0 } }
    func loadAll() throws -> [VaultItem] { Array(items.values) }
    func save(_ item: VaultItem) throws { items[item.id] = item }
    func delete(_ id: UUID) throws { items[id] = nil }
}

/// Der Tresor: entsperren mit Touch ID (oder Mac-Passwort), automatisch wieder sperren.
/// Gesperrt liegen keine Einträge im Speicher.
@Observable
final class VaultStore {
    private(set) var isLocked = true
    private(set) var items: [VaultItem] = []
    private(set) var lastError: String?

    @ObservationIgnored private let storage: VaultStorage
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var lastActivity = Date.now
    @ObservationIgnored private var lockTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(storage: VaultStorage, settings: AppSettings) {
        self.storage = storage
        self.settings = settings
    }

    var sortedItems: [VaultItem] {
        items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    // MARK: Entsperren / Sperren

    /// Touch ID, Apple Watch oder Mac-Passwort (vom System abgefragt – NotchCove sieht es nie).
    func unlock() async {
        let context = LAContext()
        context.localizedCancelTitle = String(localized: "Abbrechen")
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            let reason = error?.localizedDescription ?? String(localized: "keine Anmeldemethode")
            lastError = String(localized: "Entsperren nicht möglich: \(reason)")
            return
        }
        do {
            NSApp.activate()
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                           localizedReason: String(localized: "deinen NotchCove-Tresor zu entsperren"))
            guard success else { return }
            try unlockWithoutPrompt()
        } catch let laError as LAError where laError.code == .userCancel || laError.code == .appCancel || laError.code == .systemCancel {
            return
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Lädt die Einträge (nach erfolgreicher Anmeldung; in Tests direkt).
    func unlockWithoutPrompt() throws {
        items = try storage.loadAll()
        isLocked = false
        lastError = nil
        touch()
    }

    func lock() {
        items = []
        isLocked = true
        lockTask?.cancel()
        lockTask = nil
    }

    /// Jede Benutzung verlängert die Zeit bis zum automatischen Sperren.
    func touch() {
        lastActivity = .now
        scheduleAutoLock()
    }

    /// Insel geschlossen: bei „Sofort“ sperren.
    func islandClosed() {
        if settings.vaultAutoLock == .onClose { lock() }
    }

    func startObservingSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lock() }
            })
        }
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.lock() }
        })
    }

    private func scheduleAutoLock() {
        lockTask?.cancel()
        guard let timeout = settings.vaultAutoLock.interval else { return }
        lockTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(timeout))
            guard !Task.isCancelled, let self,
                  VaultLockLogic.shouldLock(lastActivity: self.lastActivity, now: .now, timeout: timeout) else { return }
            self.lock()
        }
    }

    // MARK: Ändern

    @discardableResult
    func save(_ item: VaultItem) -> Bool {
        guard !isLocked else { return false }
        var item = item
        item.updatedAt = .now
        do {
            try storage.save(item)
            if let index = items.firstIndex(where: { $0.id == item.id }) { items[index] = item } else { items.append(item) }
            touch()
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func delete(_ id: UUID) {
        guard !isLocked else { return }
        do {
            try storage.delete(id)
            items.removeAll { $0.id == id }
            touch()
        } catch {
            lastError = error.localizedDescription
        }
    }
}

/// Legt Geheimnisse als „vertraulich“ markiert in die Zwischenablage und leert sie nach einer Weile.
enum SecureClipboard {
    static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    /// `pasteboard` nur für Tests austauschbar
    @discardableResult
    static func copy(_ secret: String, clearAfter seconds: TimeInterval, pasteboard: NSPasteboard = .general) -> Int {
        pasteboard.clearContents()
        pasteboard.declareTypes([.string, concealedType], owner: nil)
        pasteboard.setString(secret, forType: .string)
        pasteboard.setData(Data(), forType: concealedType)
        let changeCount = pasteboard.changeCount
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            // Nur leeren, wenn inzwischen nichts anderes kopiert wurde
            if pasteboard.changeCount == changeCount { pasteboard.clearContents() }
        }
        return changeCount
    }
}
