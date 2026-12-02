import AVFoundation
import Foundation

/// Speaks Dutch text aloud. The reader depends on this protocol so tests can check what would be
/// spoken without playing audio.
protocol Speaker: AnyObject {
    func speak(_ text: String)
    func stop()
}

/// Picks the Dutch voice to use. Pure logic over voice descriptions, so it can be unit-tested with
/// made-up voice lists.
nonisolated enum VoiceSelection {
    struct Candidate: Equatable, Sendable {
        var identifier: String
        /// BCP 47 language, e.g. "nl-NL".
        var language: String
        /// `AVSpeechSynthesisVoiceQuality` raw value: 1 default, 2 enhanced, 3 premium.
        var quality: Int
    }

    /// Netherlands Dutch is preferred over Belgian Dutch when qualities tie.
    static let preferredLanguageTag = "nl-NL"

    /// The best installed Dutch voice: highest quality first (premium, enhanced, default), then
    /// Netherlands Dutch, then a stable order. Nil when no Dutch voice is installed.
    static func best(among voices: [Candidate]) -> Candidate? {
        let preferred = preferredLanguageTag.lowercased()
        let matching = voices.filter { languageCode(of: $0.language) == Dutch.code }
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

/// `Speaker` backed by `AVSpeechSynthesizer`, using the best installed Dutch voice.
final class SpeechService: Speaker {
    static let shared = SpeechService()

    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stop()
        #if os(iOS)
        // Play even when the ring/silent switch is on silent, and lower other audio meanwhile.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        synthesizer.speak(Self.utterance(for: text))
    }

    func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }

    /// The utterance for `text`, with the best installed Dutch voice (or the system's default one).
    static func utterance(for text: String,
                          voices: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices()) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice(among: voices)
        // Slightly slower than normal speech helps learners.
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
        return utterance
    }

    static func voice(among voices: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices()) -> AVSpeechSynthesisVoice? {
        let candidates = voices.map {
            VoiceSelection.Candidate(identifier: $0.identifier, language: $0.language, quality: $0.quality.rawValue)
        }
        if let best = VoiceSelection.best(among: candidates),
           let voice = voices.first(where: { $0.identifier == best.identifier }) {
            return voice
        }
        return AVSpeechSynthesisVoice(language: VoiceSelection.preferredLanguageTag)
    }
}
