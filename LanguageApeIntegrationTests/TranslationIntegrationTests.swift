import Foundation
import Testing
@preconcurrency import Translation
@testable import LanguageApe

/// Real on-device Dutch translation through `TranslationService`.
///
/// Needs the Dutch pack installed into English. Runs on a Mac or a physical iPhone; the
/// Translation framework doesn't work in the iOS Simulator, so these are skipped there, and they
/// are skipped too when the Dutch pack isn't installed.
@Suite(.serialized)
struct TranslationIntegrationTests {
    /// The language the app translates into when it's English (e.g. en-GB), so the test uses the
    /// same pack the user installed. Falls back to plain English on non-English devices, because
    /// the expectations below are English.
    nonisolated static let english: Locale.Language = {
        let target = Dutch.translationTarget
        return target.languageCode == .english ? target : Locale.Language(identifier: "en")
    }()

    static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    private func translator() async throws -> TranslationService {
        if Self.isSimulator { try Test.cancel("Translation doesn't run in the iOS Simulator.") }
        let status = await AppState.systemStatus(target: Self.english)
        if status != .installed {
            try Test.cancel("Dutch → \(Self.english.maximalIdentifier) pack isn't installed (\(status)).")
        }
        return TranslationService(target: Self.english)
    }

    @Test(arguments: [
        ("de hond", ["dog"]),
        ("Goedemorgen", ["good morning"]),
        ("het huis", ["house", "home"]),
        ("Dank je wel", ["thank"]),
    ])
    func translatesIntoEnglish(text: String, acceptable: [String]) async throws {
        let service = try await translator()
        let translated = try await service.translate(text).get().lowercased()
        #expect(acceptable.contains { translated.contains($0) }, "\(text) → \(translated)")
    }

    @Test func cachesResults() async throws {
        let service = try await translator()
        #expect(service.cachedTranslation(of: "de kat") == nil)
        let first = try await service.translate("de kat").get()
        #expect(service.cachedTranslation(of: "de kat") == first)
    }

    @Test func translatesAWholeSentence() async throws {
        let service = try await translator()
        let translated = try await service.translate("Ik fiets elke dag naar mijn werk.").get().lowercased()
        #expect(translated.contains("bike") || translated.contains("cycle"), "→ \(translated)")
        #expect(translated.contains("work"), "→ \(translated)")
    }

    @Test func translatesASeparableVerbInContext() async throws {
        let service = try await translator()
        let translated = try await service.translate("Ik bel mijn moeder morgen op.").get().lowercased()
        #expect(translated.contains("call") || translated.contains("phone") || translated.contains("ring"),
                "→ \(translated)")
    }
}
