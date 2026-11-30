import Foundation
import Observation
@preconcurrency import Translation

/// Translates selections in the reader using an installed on-device translation pack.
@Observable
final class TranslationService {
    enum Failure: Error, Equatable {
        case notInstalled
        case other(String)
    }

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
