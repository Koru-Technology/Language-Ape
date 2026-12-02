import AVFoundation
import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Records what would be spoken, instead of playing audio.
final class FakeSpeaker: Speaker {
    private(set) var spoken: [String] = []
    private(set) var stopCount = 0

    func speak(_ text: String) { spoken.append(text) }
    func stop() { stopCount += 1 }
}

/// The popover's actions: translating the whole sentence, speaking, and dictionary look-up.
struct PopoverActionsTests {
    let container: ModelContainer

    init() throws {
        container = try ModelContainer.languageApe(inMemory: true)
    }

    /// One paragraph, laid out on a single line: word k spans x = k*60 ..< k*60 + 50.
    private func makeModel(_ text: String, translator: FakeTranslator = FakeTranslator()) -> ReaderModel {
        let story = Story(title: "Verhaal")
        container.mainContext.insert(story)
        story.appendPage(text: text, imageData: nil)
        let model = ReaderModel(story: story, translator: translator)
        model.rebuildPage()
        if let page = model.page {
            var frames: [Int: CGRect] = [:]
            for (k, index) in page.wordIndices.enumerated() {
                frames[index] = CGRect(x: CGFloat(k) * 60, y: 0, width: 50, height: 20)
            }
            model.frames.frames = frames
        }
        return model
    }

    private func tapWord(_ k: Int, in model: ReaderModel) async {
        model.tap(at: CGPoint(x: CGFloat(k) * 60 + 25, y: 10))
        await model.translationTask?.value
    }

    private func settleSentence(_ model: ReaderModel) async {
        await model.sentenceTask?.value
    }

    // MARK: - Sentence translation

    @Test func translatesTheContextSentence() async throws {
        let translator = FakeTranslator(delay: .milliseconds(5))
        let model = makeModel("Hallo mooie wereld. De hond rent.", translator: translator)
        await tapWord(1, in: model)
        #expect(model.card?.translation == "EN(mooie)")
        #expect(model.card?.sentence == nil)

        model.translateSentence()
        #expect(model.card?.sentence == .loading)
        await settleSentence(model)
        #expect(model.card?.sentence == .translated("EN(Hallo mooie wereld.)"))
        #expect(model.card?.translation == "EN(mooie)", "The word translation stays")
    }

    @Test func sentenceTranslationIsCached() async throws {
        let translator = FakeTranslator()
        let model = makeModel("Hallo mooie wereld.", translator: translator)
        await tapWord(0, in: model)
        model.translateSentence()
        await settleSentence(model)
        #expect(translator.requests == ["Hallo", "Hallo mooie wereld."])

        // Another word in the same sentence: the sentence comes straight from the cache.
        await tapWord(2, in: model)
        model.translateSentence()
        #expect(model.card?.sentence == .translated("EN(Hallo mooie wereld.)"))
        #expect(translator.requests == ["Hallo", "Hallo mooie wereld.", "wereld"])
    }

    @Test func sentenceFailureShowsMessage() async throws {
        let translator = FakeTranslator()
        let model = makeModel("Hallo mooie wereld.", translator: translator)
        await tapWord(0, in: model)
        translator.failure = .other("Translation failed.")
        model.translateSentence()
        await settleSentence(model)
        #expect(model.card?.sentence == .failed("Translation failed."))
        #expect(model.card?.translation == "EN(Hallo)")
        #expect(!model.showInstallSheet)

        // Tapping the button again retries.
        translator.failure = nil
        model.toggleSentenceTranslation()
        await settleSentence(model)
        #expect(model.card?.sentence == .translated("EN(Hallo mooie wereld.)"))
    }

    @Test func sentencePackMissingOffersInstall() async throws {
        let translator = FakeTranslator()
        let model = makeModel("Hallo mooie wereld.", translator: translator)
        await tapWord(0, in: model)
        translator.failure = .notInstalled
        model.translateSentence()
        await settleSentence(model)
        #expect(model.card?.sentence == .failed("\(Dutch.displayName) isn't downloaded."))
        #expect(model.showInstallSheet)
    }

    @Test func staleSentenceResultIsIgnored() async throws {
        let translator = FakeTranslator(delay: .milliseconds(40))
        let model = makeModel("Hallo mooie wereld. De hond rent.", translator: translator)
        await tapWord(0, in: model)
        model.translateSentence()
        #expect(model.card?.sentence == .loading)

        // Select a word in the other sentence before the first sentence comes back.
        model.tap(at: CGPoint(x: 4 * 60 + 25, y: 10))
        #expect(model.card?.source == "hond")
        #expect(model.card?.sentence == nil, "A new selection starts without a sentence translation")
        await settleSentence(model)
        await model.translationTask?.value
        #expect(model.card?.sentence == nil)
        #expect(model.card?.translation == "EN(hond)")
    }

    @Test func toggleHidesTheSentenceTranslation() async throws {
        let model = makeModel("Hallo mooie wereld.")
        await tapWord(0, in: model)
        model.toggleSentenceTranslation()
        await settleSentence(model)
        #expect(model.card?.sentenceTranslation == "EN(Hallo mooie wereld.)")
        model.toggleSentenceTranslation()
        #expect(model.card?.sentence == nil)
    }

    @Test func singleWordSentenceHasNothingMoreToTranslate() async throws {
        let translator = FakeTranslator()
        let model = makeModel("Hallo.", translator: translator)
        await tapWord(0, in: model)
        #expect(model.card?.canTranslateSentence == false)
        model.translateSentence()
        #expect(model.card?.sentence == nil)
        #expect(translator.requests == ["Hallo"])
    }

    @Test func closingThePopoverDropsAPendingSentence() async throws {
        let translator = FakeTranslator(delay: .milliseconds(20))
        let model = makeModel("Hallo mooie wereld.", translator: translator)
        await tapWord(0, in: model)
        model.translateSentence()
        model.closeCard()
        await settleSentence(model)
        #expect(model.card == nil)
    }

    @Test(arguments: [
        ("mooie", "Hallo mooie wereld.", true),
        ("Hallo mooie wereld", "Hallo mooie wereld.", false),
        ("Hallo", "", false),
        ("hond", "De hond rent.", true),
    ])
    func canTranslateSentence(source: String, context: String, expected: Bool) {
        let content = TranslationCardContent(source: source, context: context, phase: .translated("x"))
        #expect(content.canTranslateSentence == expected)
    }

    // MARK: - Speaking

    @Test func speaksTheSelectionAndTheSentence() async throws {
        let speaker = FakeSpeaker()
        let model = makeModel("Op zondag fietsen we.")
        model.speaker = speaker
        await tapWord(2, in: model)
        #expect(model.card?.source == "fietsen")

        model.speakSelection()
        model.speakSentence()
        #expect(speaker.spoken == ["fietsen", "Op zondag fietsen we."])

        model.stopSpeaking()
        #expect(speaker.stopCount == 1)
    }

    @Test func speakingWithoutASelectionDoesNothing() {
        let speaker = FakeSpeaker()
        let model = makeModel("Hallo mooie.")
        model.speaker = speaker
        model.speakSelection()
        model.speakSentence()
        #expect(speaker.spoken.isEmpty)
    }

    // MARK: - Voice selection

    nonisolated static let voices: [VoiceSelection.Candidate] = [
        .init(identifier: "nl.be.enhanced", language: "nl-BE", quality: 2),
        .init(identifier: "nl.nl.default", language: "nl-NL", quality: 1),
        .init(identifier: "nl.be.default", language: "nl-BE", quality: 1),
        .init(identifier: "es.premium", language: "es-ES", quality: 3),
        .init(identifier: "en.premium", language: "en-US", quality: 3),
    ]

    @Test func betterQualityBeatsTheMainRegion() {
        #expect(VoiceSelection.best(among: Self.voices)?.identifier == "nl.be.enhanced")
    }

    @Test func sameQualityPrefersNetherlandsDutch() {
        let defaults = Self.voices.filter { $0.quality == 1 }
        #expect(VoiceSelection.best(among: defaults)?.identifier == "nl.nl.default")
    }

    @Test func premiumBeatsEnhanced() {
        let voices = Self.voices + [.init(identifier: "nl.nl.premium", language: "nl-NL", quality: 3)]
        #expect(VoiceSelection.best(among: voices)?.identifier == "nl.nl.premium")
    }

    @Test func noDutchVoice() {
        let others = Self.voices.filter { !$0.language.hasPrefix("nl") }
        #expect(VoiceSelection.best(among: others) == nil)
    }

    @Test func languageCodeParsing() {
        #expect(VoiceSelection.languageCode(of: "nl_NL") == "nl")
        #expect(VoiceSelection.languageCode(of: "NL-be") == "nl")
        #expect(VoiceSelection.languageCode(of: "en-US") == "en")
    }

    @Test func utteranceUsesADutchVoice() {
        let utterance = SpeechService.utterance(for: "tekst")
        #expect(utterance.speechString == "tekst")
        // The system may have no Dutch voice at all; when it has one, it must be Dutch.
        if let voice = utterance.voice {
            #expect(VoiceSelection.languageCode(of: voice.language) == Dutch.code, "Voice: \(voice.language)")
        }
    }

    // MARK: - Dictionary

    @Test func dictionaryTermIsTrimmed() {
        #expect(DictionaryLookup.normalizedTerm("  hond, ") == "hond")
        #expect(DictionaryLookup.hasDefinition(for: " ... ") == false)
    }

    #if os(macOS)
    @Test func dictionaryURLEncodesPhrases() {
        #expect(DictionaryLookup.url(for: "de hond")?.absoluteString == "dict://de%20hond")
        #expect(DictionaryLookup.url(for: "één")?.absoluteString == "dict://%C3%A9%C3%A9n")
    }
    #endif
}
