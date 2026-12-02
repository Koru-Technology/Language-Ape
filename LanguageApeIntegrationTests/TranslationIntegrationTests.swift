import Foundation
import Testing
@preconcurrency import Translation
@testable import LanguageApe

/// Real on-device translation through `TranslationService`.
///
/// Needs the language packs installed into English. Runs on a Mac or a physical iPhone; the
/// Translation framework doesn't work in the iOS Simulator, so these are skipped there, and a
/// language whose pack isn't installed is skipped too.
@Suite(.serialized)
struct TranslationIntegrationTests {
    /// The language the app translates into: the device's English variant (e.g. en-GB), so the test
    /// uses the same pack the user installed. Falls back to plain English on non-English devices.
    nonisolated static let english: Locale.Language = {
        let native = StudyLanguage.nativeLanguage
        return native.languageCode == .english ? native : Locale.Language(identifier: "en")
    }()

    static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    private func translator(for language: StudyLanguage) async throws -> TranslationService {
        if Self.isSimulator { try Test.cancel("Translation doesn't run in the iOS Simulator.") }
        let status = await AppState.systemStatus(of: language, native: Self.english)
        if status != .installed {
            try Test.cancel("\(language.displayName) → \(Self.english.maximalIdentifier) pack isn't installed (\(status)).")
        }
        return TranslationService(source: language, target: Self.english)
    }

    @Test(arguments: [
        (StudyLanguage.spanish, "el perro", ["dog"]),
        (StudyLanguage.dutch, "de hond", ["dog"]),
        (StudyLanguage.japanese, "犬", ["dog"]),
        (StudyLanguage.spanish, "Buenos días", ["good morning", "hello"]),
        (StudyLanguage.dutch, "Goedemorgen", ["good morning"]),
    ])
    func translatesIntoEnglish(language: StudyLanguage, text: String, acceptable: [String]) async throws {
        let service = try await translator(for: language)
        let translated = try await service.translate(text).get().lowercased()
        #expect(acceptable.contains { translated.contains($0) }, "\(text) → \(translated)")
    }

    @Test func cachesResults() async throws {
        let service = try await translator(for: .spanish)
        #expect(service.cachedTranslation(of: "la casa") == nil)
        let first = try await service.translate("la casa").get()
        #expect(service.cachedTranslation(of: "la casa") == first)
    }

    @Test func translatesAWholeSentence() async throws {
        let service = try await translator(for: .dutch)
        let translated = try await service.translate("Ik fiets elke dag naar mijn werk.").get().lowercased()
        #expect(translated.contains("bike") || translated.contains("cycle"), "→ \(translated)")
        #expect(translated.contains("work"), "→ \(translated)")
    }
}
