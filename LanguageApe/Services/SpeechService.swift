import AVFoundation
import Foundation

/// Speaks study-language text aloud. The reader depends on this protocol so tests can check what
/// would be spoken without playing audio.
protocol Speaker: AnyObject {
    func speak(_ text: String, language: StudyLanguage)
    func stop()
}

/// Picks the voice to use for a study language. Pure logic over voice descriptions, so it can be
/// unit-tested with made-up voice lists.
nonisolated enum VoiceSelection {
    struct Candidate: Equatable, Sendable {
        var identifier: String
        /// BCP 47 language, e.g. "es-ES".
        var language: String
        /// `AVSpeechSynthesisVoiceQuality` raw value: 1 default, 2 enhanced, 3 premium.
        var quality: Int
    }

    /// The region each study language's voices prefer when qualities tie.
    static func preferredLanguageTag(for language: StudyLanguage) -> String {
        switch language {
        case .spanish: "es-ES"
        case .dutch: "nl-NL"
        case .japanese: "ja-JP"
        }
    }

    /// The best installed voice for `language`: highest quality first (premium, enhanced, default),
    /// then the language's main region, then a stable order. Nil when no voice speaks the language.
    static func best(for language: StudyLanguage, among voices: [Candidate]) -> Candidate? {
        let preferred = preferredLanguageTag(for: language).lowercased()
        let matching = voices.filter { languageCode(of: $0.language) == language.code }
        return matching.min { a, b in
            if a.quality != b.quality { return a.quality > b.quality }
            let aPreferred = a.language.lowercased() == preferred
            let bPreferred = b.language.lowercased() == preferred
            if aPreferred != bPreferred { return aPreferred }
            return a.identifier < b.identifier
        }
    }

    static func languageCode(of tag: String) -> String {
        String(tag.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "")
    }
}

/// `Speaker` backed by `AVSpeechSynthesizer`, using the best installed voice for each language.
final class SpeechService: Speaker {
    static let shared = SpeechService()

    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String, language: StudyLanguage) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stop()
        #if os(iOS)
        // Play even when the ring/silent switch is on silent, and lower other audio meanwhile.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        synthesizer.speak(Self.utterance(for: text, language: language))
    }

    func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }

    /// The utterance for `text`, with the best installed voice for `language`
    /// (or the system's default voice for it).
    static func utterance(for text: String, language: StudyLanguage,
                          voices: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices()) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice(for: language, among: voices)
        // Slightly slower than normal speech helps learners.
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
        return utterance
    }

    static func voice(for language: StudyLanguage,
                      among voices: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices()) -> AVSpeechSynthesisVoice? {
        let candidates = voices.map {
            VoiceSelection.Candidate(identifier: $0.identifier, language: $0.language, quality: $0.quality.rawValue)
        }
        if let best = VoiceSelection.best(for: language, among: candidates),
           let voice = voices.first(where: { $0.identifier == best.identifier }) {
            return voice
        }
        return AVSpeechSynthesisVoice(language: VoiceSelection.preferredLanguageTag(for: language))
    }
}
