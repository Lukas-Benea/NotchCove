import CryptoKit
import Foundation

/// Ein Eintrag im Tresor.
nonisolated struct VaultItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var username: String = ""
    var password: String = ""
    var website: String = ""
    var notes: String = ""
    /// Base32-Geheimnis für 2FA-Codes (TOTP)
    var totpSecret: String = ""
    var createdAt = Date.now
    var updatedAt = Date.now

    var websiteURL: URL? {
        let text = website.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return URL(string: text.contains("://") ? text : "https://" + text)
    }
}

// MARK: - TOTP (RFC 6238)

nonisolated enum TOTP {
    struct Parameters: Equatable {
        var secret: Data
        var digits = 6
        var period: TimeInterval = 30
    }

    /// Base32 (RFC 4648), Leerzeichen und Kleinbuchstaben erlaubt
    static func base32Decode(_ string: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        let cleaned = string.uppercased().filter { !$0.isWhitespace && $0 != "=" && $0 != "-" }
        guard !cleaned.isEmpty else { return nil }
        var buffer = 0, bits = 0
        var bytes: [UInt8] = []
        for character in cleaned {
            guard let value = alphabet.firstIndex(of: character) else { return nil }
            buffer = (buffer << 5) | value
            bits += 5
            if bits >= 8 {
                bits -= 8
                bytes.append(UInt8((buffer >> bits) & 0xFF))
            }
        }
        return Data(bytes)
    }

    static func code(_ parameters: Parameters, at date: Date) -> String {
        let counter = UInt64(floor(date.timeIntervalSince1970 / parameters.period))
        var bigEndian = counter.bigEndian
        let message = Data(bytes: &bigEndian, count: MemoryLayout<UInt64>.size)
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: parameters.secret))
        let hash = Array(mac)
        let offset = Int(hash[hash.count - 1] & 0x0F)
        let truncated = (UInt32(hash[offset] & 0x7F) << 24) | (UInt32(hash[offset + 1]) << 16)
            | (UInt32(hash[offset + 2]) << 8) | UInt32(hash[offset + 3])
        let modulo = UInt32(pow(10, Double(parameters.digits)))
        let value = truncated % modulo
        let text = String(value)
        return String(repeating: "0", count: max(0, parameters.digits - text.count)) + text
    }

    static func secondsRemaining(_ parameters: Parameters, at date: Date) -> TimeInterval {
        parameters.period - date.timeIntervalSince1970.truncatingRemainder(dividingBy: parameters.period)
    }

    /// Geheimnis aus Base32 oder aus einem `otpauth://totp/…?secret=…` Link
    static func parameters(from input: String) -> Parameters? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("otpauth://"), let components = URLComponents(string: trimmed) {
            let query = Dictionary((components.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") },
                                   uniquingKeysWith: { a, _ in a })
            guard let secret = query["secret"].flatMap(base32Decode) else { return nil }
            if let algorithm = query["algorithm"], algorithm.uppercased() != "SHA1" { return nil }
            return Parameters(secret: secret,
                              digits: Int(query["digits"] ?? "") ?? 6,
                              period: TimeInterval(Int(query["period"] ?? "") ?? 30))
        }
        return base32Decode(trimmed).map { Parameters(secret: $0) }
    }
}

// MARK: - Generator

nonisolated enum PasswordGenerator {
    struct Options: Equatable, Codable {
        var length = 20
        var uppercase = true
        var lowercase = true
        var digits = true
        var symbols = true
        /// Verwechselbare Zeichen weglassen (0/O, 1/l/I)
        var avoidAmbiguous = true
    }

    static let ambiguous = Set("0O1lI|`'\"")

    static func characterSets(_ options: Options) -> [[Character]] {
        var sets: [String] = []
        if options.uppercase { sets.append("ABCDEFGHIJKLMNOPQRSTUVWXYZ") }
        if options.lowercase { sets.append("abcdefghijklmnopqrstuvwxyz") }
        if options.digits { sets.append("0123456789") }
        if options.symbols { sets.append("!#$%&*+-=?@^_~.,:;") }
        return sets.map { Array($0).filter { !options.avoidAmbiguous || !ambiguous.contains($0) } }.filter { !$0.isEmpty }
    }

    /// Mindestens ein Zeichen aus jeder gewählten Gruppe, zufällig gemischt (Systemzufall).
    static func generate(_ options: Options) -> String {
        var generator = SystemRandomNumberGenerator()
        return generate(options, using: &generator)
    }

    static func generate<G: RandomNumberGenerator>(_ options: Options, using generator: inout G) -> String {
        let sets = characterSets(options)
        guard !sets.isEmpty else { return "" }
        let length = max(options.length, sets.count)
        let all = sets.flatMap { $0 }
        var characters = sets.map { $0.randomElement(using: &generator)! }
        while characters.count < length { characters.append(all.randomElement(using: &generator)!) }
        characters.shuffle(using: &generator)
        return String(characters)
    }
}

// MARK: - Passwort-Check (lokal)

nonisolated enum PasswordCheck {
    enum Strength: Int, Comparable {
        case weak, medium, strong
        static func < (a: Strength, b: Strength) -> Bool { a.rawValue < b.rawValue }

        var title: String {
            switch self {
            case .weak: String(localized: "Schwach")
            case .medium: String(localized: "Mittel")
            case .strong: String(localized: "Stark")
            }
        }
    }

    /// Kleine lokale Liste sehr häufiger Passwörter (keine Daten verlassen den Mac).
    static let common: Set<String> = [
        "123456", "123456789", "12345678", "password", "passwort", "qwerty", "qwertz", "111111", "123123",
        "abc123", "1234567", "password1", "12345", "1234567890", "000000", "iloveyou", "admin", "welcome",
        "monkey", "dragon", "letmein", "football", "hallo", "hallo123", "schalke04", "fussball", "sommer",
        "master", "login", "geheim", "passwort1", "test", "test123", "qwerty123", "1q2w3e4r", "asdfgh",
    ]

    /// Grobe Entropie: Länge × log2(Zeichenvorrat), Abzug für bekannte Muster.
    static func entropy(_ password: String) -> Double {
        guard !password.isEmpty else { return 0 }
        var pool = 0
        if password.contains(where: \.isLowercase) { pool += 26 }
        if password.contains(where: \.isUppercase) { pool += 26 }
        if password.contains(where: \.isNumber) { pool += 10 }
        if password.contains(where: { !$0.isLetter && !$0.isNumber }) { pool += 32 }
        var bits = Double(password.count) * log2(Double(max(pool, 1)))
        let uniqueRatio = Double(Set(password).count) / Double(password.count)
        if uniqueRatio < 0.5 { bits *= 0.6 } // viele Wiederholungen
        return bits
    }

    static func strength(_ password: String) -> Strength {
        if password.count < 8 || common.contains(password.lowercased()) { return .weak }
        let bits = entropy(password)
        if bits >= 70 { return .strong }
        if bits >= 45 { return .medium }
        return .weak
    }

    /// IDs der Einträge, deren Passwort auch woanders verwendet wird.
    static func reusedIDs(_ items: [VaultItem]) -> Set<UUID> {
        let groups = Dictionary(grouping: items.filter { !$0.password.isEmpty }, by: \.password)
        return Set(groups.values.filter { $0.count > 1 }.flatMap { $0.map(\.id) })
    }

    struct Report: Equatable {
        var weak: Set<UUID>
        var reused: Set<UUID>
        var count: Int { weak.union(reused).count }
    }

    static func report(_ items: [VaultItem]) -> Report {
        Report(weak: Set(items.filter { !$0.password.isEmpty && strength($0.password) == .weak }.map(\.id)),
               reused: reusedIDs(items))
    }
}

// MARK: - Sperren

nonisolated enum VaultLockLogic {
    /// `nil` = nur beim Schließen der Insel sperren
    static func shouldLock(lastActivity: Date, now: Date, timeout: TimeInterval?) -> Bool {
        guard let timeout else { return false }
        return now.timeIntervalSince(lastActivity) >= timeout
    }
}
