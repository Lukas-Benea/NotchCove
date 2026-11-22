import AppKit
import Foundation
import Testing
@testable import NotchCove

/// Ausschließlich Testdaten – keine echten Passwörter.
struct TOTPTests {
    /// RFC 6238, Anhang B: Geheimnis "12345678901234567890" (ASCII), SHA-1
    let rfcSecret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"

    @Test(arguments: [
        (59.0, "94287082"),
        (1111111109.0, "07081804"),
        (1111111111.0, "14050471"),
        (1234567890.0, "89005924"),
        (2000000000.0, "69279037"),
    ])
    func rfcVectors(time: Double, expected: String) throws {
        let secret = try #require(TOTP.base32Decode(rfcSecret))
        #expect(TOTP.code(.init(secret: secret, digits: 8), at: Date(timeIntervalSince1970: time)) == expected)
    }

    @Test func sixDigitsAndCountdown() throws {
        let secret = try #require(TOTP.base32Decode(rfcSecret))
        let parameters = TOTP.Parameters(secret: secret)
        #expect(TOTP.code(parameters, at: Date(timeIntervalSince1970: 59)) == "287082")
        #expect(TOTP.secondsRemaining(parameters, at: Date(timeIntervalSince1970: 59)) == 1)
    }

    @Test func base32Tolerance() {
        #expect(TOTP.base32Decode("gezd gnbv") == TOTP.base32Decode("GEZDGNBV"))
        #expect(TOTP.base32Decode("not base32 !") == nil)
        #expect(TOTP.base32Decode("") == nil)
    }

    @Test func otpauthLinks() throws {
        let link = "otpauth://totp/Test:demo@example.com?secret=\(rfcSecret)&issuer=Test&digits=8&period=30"
        let parameters = try #require(TOTP.parameters(from: link))
        #expect(parameters.digits == 8)
        #expect(TOTP.code(parameters, at: Date(timeIntervalSince1970: 59)) == "94287082")
        #expect(TOTP.parameters(from: "otpauth://totp/x?secret=\(rfcSecret)&algorithm=SHA256") == nil, "nur SHA-1 unterstützt")
        #expect(TOTP.parameters(from: "") == nil)
    }
}

struct GeneratorAndCheckTests {
    @Test func generatorRespectsOptions() {
        var options = PasswordGenerator.Options(length: 32)
        for _ in 0..<20 {
            let password = PasswordGenerator.generate(options)
            #expect(password.count == 32)
            #expect(password.contains(where: \.isUppercase) && password.contains(where: \.isLowercase))
            #expect(password.contains { $0.isNumber })
            #expect(password.contains(where: { "!#$%&*+-=?@^_~.,:;".contains($0) }))
            #expect(!password.contains(where: PasswordGenerator.ambiguous.contains))
        }
        options = .init(length: 12, uppercase: false, lowercase: false, digits: true, symbols: false)
        #expect(PasswordGenerator.generate(options).allSatisfy { $0.isNumber })
        options = .init(length: 12, uppercase: false, lowercase: false, digits: false, symbols: false)
        #expect(PasswordGenerator.generate(options).isEmpty)
    }

    @Test func generatedPasswordsAreStrongAndDifferent() {
        let a = PasswordGenerator.generate(.init())
        let b = PasswordGenerator.generate(.init())
        #expect(a != b)
        #expect(PasswordCheck.strength(a) == .strong)
    }

    @Test func strength() {
        #expect(PasswordCheck.strength("passwort") == .weak, "häufiges Passwort")
        #expect(PasswordCheck.strength("Ab1!") == .weak, "zu kurz")
        #expect(PasswordCheck.strength("aaaaaaaaaaaa") == .weak, "Wiederholung")
        #expect(PasswordCheck.strength("Sommer24") == .medium)
        #expect(PasswordCheck.strength("t9#Vq2!mLx7@Rk4p") == .strong)
    }

    @Test func reusedAndReport() {
        let a = VaultItem(title: "Test A", password: "Gleich#Passwort1")
        let b = VaultItem(title: "Test B", password: "Gleich#Passwort1")
        let c = VaultItem(title: "Test C", password: "123456")
        let report = PasswordCheck.report([a, b, c])
        #expect(report.reused == [a.id, b.id])
        #expect(report.weak == [c.id])
        #expect(report.count == 3)
    }

    @Test func autoLockTiming() {
        let start = Date(timeIntervalSince1970: 1000)
        #expect(!VaultLockLogic.shouldLock(lastActivity: start, now: start.addingTimeInterval(299), timeout: 300))
        #expect(VaultLockLogic.shouldLock(lastActivity: start, now: start.addingTimeInterval(300), timeout: 300))
        #expect(!VaultLockLogic.shouldLock(lastActivity: start, now: start.addingTimeInterval(9999), timeout: nil))
    }

    @Test func websiteURL() {
        #expect(VaultItem(title: "x", website: "example.com").websiteURL?.absoluteString == "https://example.com")
        #expect(VaultItem(title: "x").websiteURL == nil)
    }
}

struct VaultStoreTests {
    let settings: AppSettings

    init() throws {
        settings = AppSettings(defaults: try #require(UserDefaults(suiteName: "NotchCoveTests-\(UUID().uuidString)")))
    }

    @Test func lockedVaultHoldsNothing() throws {
        let storage = InMemoryVaultStorage([VaultItem(title: "Testkonto", username: "demo", password: "Test#1234abcd")])
        let vault = VaultStore(storage: storage, settings: settings)
        #expect(vault.isLocked && vault.items.isEmpty)
        #expect(!vault.save(VaultItem(title: "x")), "Gesperrt: nichts speichern")
        try vault.unlockWithoutPrompt()
        #expect(vault.items.count == 1)
        vault.lock()
        #expect(vault.isLocked && vault.items.isEmpty, "Beim Sperren aus dem Speicher entfernen")
    }

    @Test func crud() throws {
        let storage = InMemoryVaultStorage()
        let vault = VaultStore(storage: storage, settings: settings)
        try vault.unlockWithoutPrompt()
        var item = VaultItem(title: "Testkonto", username: "demo@example.com", password: "Test#1234abcd")
        #expect(vault.save(item))
        item.password = "Neu#5678efgh"
        #expect(vault.save(item))
        #expect(storage.items[item.id]?.password == "Neu#5678efgh")
        vault.delete(item.id)
        #expect(vault.items.isEmpty && storage.items.isEmpty)
    }

    @Test func onCloseLocksOnlyWithThatSetting() throws {
        let vault = VaultStore(storage: InMemoryVaultStorage(), settings: settings)
        try vault.unlockWithoutPrompt()
        settings.vaultAutoLock = .fiveMinutes
        vault.islandClosed()
        #expect(!vault.isLocked)
        settings.vaultAutoLock = .onClose
        vault.islandClosed()
        #expect(vault.isLocked)
    }

    @Test func defaults() {
        #expect(settings.vaultAutoLock == .fiveMinutes && settings.vaultClipboardSeconds == 30)
        #expect(settings.vaultGeneratorEnabled && settings.vaultTOTPEnabled && settings.vaultCheckEnabled)
    }
}

/// Echter Schlüsselbund, aber eigener Test-Dienst mit Testdaten, der danach vollständig gelöscht wird.
struct KeychainStorageTests {
    @Test func roundTripInTestService() throws {
        let storage = KeychainVaultStorage(service: "com.lukasbenea.notchcove.tests.\(UUID().uuidString)")
        defer { storage.deleteAll() }
        try #expect(storage.loadAll().isEmpty)

        var item = VaultItem(title: "Testkonto", username: "demo", password: "Test#1234abcd", totpSecret: "GEZDGNBV")
        try storage.save(item)
        try #expect(storage.loadAll() == [item])

        item.password = "Geaendert#5678"
        try storage.save(item)
        try #expect(storage.loadAll().first?.password == "Geaendert#5678", "Update statt Duplikat")
        try #expect(storage.loadAll().count == 1)

        try storage.delete(item.id)
        try #expect(storage.loadAll().isEmpty)
    }
}

struct SecureClipboardTests {
    @Test func marksConcealedSoHistorySkipsIt() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("NotchCoveVault-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        SecureClipboard.copy("Test#1234abcd", clearAfter: 60, pasteboard: pasteboard)
        let types = pasteboard.types?.map(\.rawValue) ?? []
        #expect(types.contains("org.nspasteboard.ConcealedType"))
        #expect(ClipboardLogic.skipReason(types: types, sourceBundleID: nil, excludedApps: [], isPaused: false) == .privateType)
        #expect(pasteboard.string(forType: .string) == "Test#1234abcd")
    }

    @Test func clearsAfterTimeoutUnlessSomethingElseWasCopied() async throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("NotchCoveVault-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        SecureClipboard.copy("Test#1234abcd", clearAfter: 0.2, pasteboard: pasteboard)
        // bis zu 3 s auf das Leeren warten (Timing auf ausgelasteten Rechnern)
        for _ in 0..<30 where pasteboard.string(forType: .string) != nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(pasteboard.string(forType: .string) == nil)

        SecureClipboard.copy("Test#1234abcd", clearAfter: 0.2, pasteboard: pasteboard)
        pasteboard.clearContents()
        pasteboard.setString("etwas anderes", forType: .string)
        try await Task.sleep(for: .milliseconds(800))
        #expect(pasteboard.string(forType: .string) == "etwas anderes", "Fremde Inhalte nicht löschen")
    }
}
