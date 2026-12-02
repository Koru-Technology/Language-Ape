import Foundation
import Observation
@preconcurrency import Translation

enum TranslationFailure: Error, Equatable {
    case notInstalled
    case other(String)
}

/// Translates text from a study language into the user's language. The reader depends on this
/// protocol, not on `TranslationService`, so tests and UI-testing mode can supply a fake.
protocol Translator: AnyObject {
    /// A previous result for `text`, if any, so the reader can show it without a loading state.
    func cachedTranslation(of text: String) -> String?
    func translate(_ text: String) async -> Result<String, TranslationFailure>
}

/// Translates selections in the reader using an installed on-device translation pack.
@Observable
final class TranslationService: Translator {
    typealias Failure = TranslationFailure

    let source: StudyLanguage
    let target: Locale.Language

    @ObservationIgnored private var session: TranslationSession?
    @ObservationIgnored private var cache: [String: String] = [:]

    init(source: StudyLanguage, target: Locale.Language) {
        self.source = source
        self.target = target
    }

    func cachedTranslation(of text: String) -> String? { cache[text] }

    func translate(_ text: String) async -> Result<String, Failure> {
        if let cached = cache[text] { return .success(cached) }
        do {
            let session = self.session ?? TranslationSession(installedSource: source.localeLanguage, target: target)
            self.session = session
            let response = try await session.translate(text)
            cache[text] = response.targetText
            return .success(response.targetText)
        } catch TranslationError.notInstalled {
            session = nil
            return .failure(.notInstalled)
        } catch {
            if (error as? TranslationError) != nil, Task.isCancelled == false {
                session = nil   // recreate on next attempt
            }
            return .failure(.other(error.localizedDescription))
        }
    }
}

/// Deterministic translator for tests and UI-testing mode: "mercado" → "EN(mercado)".
/// `responses` overrides specific inputs; `failure` makes every call fail.
final class FakeTranslator: Translator {
    var responses: [String: String]
    var failure: TranslationFailure?
    /// Simulated latency, so tests can observe the loading state.
    var delay: Duration
    private(set) var requests: [String] = []
    private var cache: [String: String] = [:]

    init(responses: [String: String] = [:], failure: TranslationFailure? = nil, delay: Duration = .zero) {
        self.responses = responses
        self.failure = failure
        self.delay = delay
    }

    static func fakeTranslation(of text: String) -> String { "EN(\(text))" }

    func cachedTranslation(of text: String) -> String? { cache[text] }

    func translate(_ text: String) async -> Result<String, TranslationFailure> {
        requests.append(text)
        if delay > .zero { try? await Task.sleep(for: delay) }
        if let failure { return .failure(failure) }
        let result = responses[text] ?? Self.fakeTranslation(of: text)
        cache[text] = result
        return .success(result)
    }
}
