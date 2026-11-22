import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Lokale KI über Apple Intelligence (Foundation Models, ab macOS 26).
/// Läuft komplett auf dem Mac. Ist Apple Intelligence nicht aktiv, sind die Funktionen unsichtbar.
enum LocalAI {
    enum Action: String, CaseIterable, Identifiable {
        case rephrase, summarize, fixGrammar, translate
        var id: String { rawValue }

        var title: String {
            switch self {
            case .rephrase: String(localized: "Umformulieren")
            case .summarize: String(localized: "Zusammenfassen")
            case .fixGrammar: String(localized: "Rechtschreibung korrigieren")
            case .translate: String(localized: "Übersetzen (DE ↔ EN)")
            }
        }

        var symbol: String {
            switch self {
            case .rephrase: "text.redaction"
            case .summarize: "text.line.first.and.arrowtriangle.forward"
            case .fixGrammar: "checkmark.seal"
            case .translate: "character.bubble"
            }
        }

        /// Anweisung an das Modell
        var instructions: String {
            switch self {
            case .rephrase:
                String(localized: "Formuliere den Text klarer und natürlicher um. Behalte Sprache, Bedeutung und Ton. Antworte nur mit dem neuen Text.")
            case .summarize:
                String(localized: "Fasse den Text in höchstens drei kurzen Stichpunkten zusammen, in der Sprache des Textes. Antworte nur mit den Stichpunkten.")
            case .fixGrammar:
                String(localized: "Korrigiere Rechtschreibung, Grammatik und Zeichensetzung. Ändere sonst nichts. Antworte nur mit dem korrigierten Text.")
            case .translate:
                String(localized: "Ist der Text Deutsch, übersetze ihn ins Englische, sonst ins Deutsche. Antworte nur mit der Übersetzung.")
            }
        }
    }

    enum Failure: LocalizedError {
        case unavailable
        case tooLong
        var errorDescription: String? {
            switch self {
            case .unavailable: String(localized: "Apple Intelligence ist nicht verfügbar")
            case .tooLong: String(localized: "Text zu lang für die lokale KI")
            }
        }
    }

    /// Maximale Textlänge (das lokale Modell hat ein begrenztes Kontextfenster)
    static let maxCharacters = 12_000

    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    static func run(_ action: Action, on text: String) async throws -> String {
        guard text.count <= maxCharacters else { throw Failure.tooLong }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), isAvailable {
            let session = LanguageModelSession(instructions: action.instructions)
            let response = try await session.respond(to: text)
            return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
        throw Failure.unavailable
    }
}
