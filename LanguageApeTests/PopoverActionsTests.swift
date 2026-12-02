import AVFoundation
import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Records what would be spoken, instead of playing audio.
final class FakeSpeaker: Speaker {
    private(set) var spoken: [(text: String, language: StudyLanguage)] = []
    private(set) var stopCount = 0

    func speak(_ text: String, language: StudyLanguage) { spoken.append((text, language)) }
    func stop() { stopCount += 1 }
}

/// The popover's actions: translating the whole sentence, speaking, and dictionary look-up.
struct PopoverActionsTests {
    let container: ModelContainer

    init() throws {
        container = try ModelContainer.languageApe(inMemory: true)
    }

    /// One paragraph, laid out on a single line: word k spans x = k*60 ..< k*60 + 50.
    private func makeModel(_ text: String, language: StudyLanguage = .spanish,
                           translator: FakeTranslator = FakeTranslator()) -> ReaderModel {
        let story = Story(title: "Cuento", language: language)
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
        let model = makeModel("Hola mundo bonito. El perro corre.", translator: translator)
        await tapWord(1, in: model)
        #expect(model.card?.translation == "EN(mundo)")
        #expect(model.card?.sentence == nil)

        model.translateSentence()
        #expect(model.card?.sentence == .loading)
        await settleSentence(model)
        #expect(model.card?.sentence == .translated("EN(Hola mundo bonito.)"))
        #expect(model.card?.translation == "EN(mundo)", "The word translation stays")
    }

    @Test func sentenceTranslationIsCached() async throws {
        let translator = FakeTranslator()
        let model = makeModel("Hola mundo bonito.", translator: translator)
        await tapWord(0, in: model)
        model.translateSentence()
        await settleSentence(model)
        #expect(translator.requests == ["Hola", "Hola mundo bonito."])

        // Another word in the same sentence: the sentence comes straight from the cache.
        await tapWord(2, in: model)
        model.translateSentence()
        #expect(model.card?.sentence == .translated("EN(Hola mundo bonito.)"))
        #expect(translator.requests == ["Hola", "Hola mundo bonito.", "bonito"])
    }

    @Test func sentenceFailureShowsMessage() async throws {
        let translator = FakeTranslator()
        let model = makeModel("Hola mundo bonito.", translator: translator)
        await tapWord(0, in: model)
        translator.failure = .other("Translation failed.")
        model.translateSentence()
        await settleSentence(model)
        #expect(model.card?.sentence == .failed("Translation failed."))
        #expect(model.card?.translation == "EN(Hola)")
        #expect(!model.showInstallSheet)

        // Tapping the button again retries.
        translator.failure = nil
        model.toggleSentenceTranslation()
        await settleSentence(model)
        #expect(model.card?.sentence == .translated("EN(Hola mundo bonito.)"))
    }

    @Test func sentencePackMissingOffersInstall() async throws {
        let translator = FakeTranslator()
        let model = makeModel("Hola mundo bonito.", translator: translator)
        await tapWord(0, in: model)
        translator.failure = .notInstalled
        model.translateSentence()
        await settleSentence(model)
        #expect(model.card?.sentence == .failed("Spanish isn't downloaded."))
        #expect(model.showInstallSheet)
    }

    @Test func staleSentenceResultIsIgnored() async throws {
        let translator = FakeTranslator(delay: .milliseconds(40))
        let model = makeModel("Hola mundo bonito. El perro corre.", translator: translator)
        await tapWord(0, in: model)
        model.translateSentence()
        #expect(model.card?.sentence == .loading)

        // Select a word in the other sentence before the first sentence comes back.
        model.tap(at: CGPoint(x: 4 * 60 + 25, y: 10))
        #expect(model.card?.source == "perro")
        #expect(model.card?.sentence == nil, "A new selection starts without a sentence translation")
        await settleSentence(model)
        await model.translationTask?.value
        #expect(model.card?.sentence == nil)
        #expect(model.card?.translation == "EN(perro)")
    }

    @Test func toggleHidesTheSentenceTranslation() async throws {
        let model = makeModel("Hola mundo bonito.")
        await tapWord(0, in: model)
        model.toggleSentenceTranslation()
        await settleSentence(model)
        #expect(model.card?.sentenceTranslation == "EN(Hola mundo bonito.)")
        model.toggleSentenceTranslation()
        #expect(model.card?.sentence == nil)
    }

    @Test func singleWordSentenceHasNothingMoreToTranslate() async throws {
        let translator = FakeTranslator()
        let model = makeModel("Hola.", translator: translator)
        await tapWord(0, in: model)
        #expect(model.card?.canTranslateSentence == false)
        model.translateSentence()
        #expect(model.card?.sentence == nil)
        #expect(translator.requests == ["Hola"])
    }

    @Test func closingThePopoverDropsAPendingSentence() async throws {
        let translator = FakeTranslator(delay: .milliseconds(20))
        let model = makeModel("Hola mundo bonito.", translator: translator)
        await tapWord(0, in: model)
        model.translateSentence()
        model.closeCard()
        await settleSentence(model)
        #expect(model.card == nil)
    }

    @Test(arguments: [
        ("mundo", "Hola mundo bonito.", true),
        ("Hola mundo bonito", "Hola mundo bonito.", false),
        ("Hola", "", false),
        ("perro", "El perro corre.", true),
    ])
    func canTranslateSentence(source: String, context: String, expected: Bool) {
        let content = TranslationCardContent(source: source, context: context, phase: .translated("x"))
        #expect(content.canTranslateSentence == expected)
    }

    // MARK: - Speaking

    @Test func speaksTheSelectionAndTheSentenceInTheStoryLanguage() async throws {
        let speaker = FakeSpeaker()
        let model = makeModel("Op zondag fietsen we.", language: .dutch)
        model.speaker = speaker
        await tapWord(2, in: model)
        #expect(model.card?.source == "fietsen")

        model.speakSelection()
        model.speakSentence()
        #expect(speaker.spoken.map(\.text) == ["fietsen", "Op zondag fietsen we."])
        #expect(speaker.spoken.allSatisfy { $0.language == .dutch })

        model.stopSpeaking()
        #expect(speaker.stopCount == 1)
    }

    @Test func speakingWithoutASelectionDoesNothing() {
        let speaker = FakeSpeaker()
        let model = makeModel("Hola mundo.")
        model.speaker = speaker
        model.speakSelection()
        model.speakSentence()
        #expect(speaker.spoken.isEmpty)
    }

    // MARK: - Voice selection

    nonisolated static let voices: [VoiceSelection.Candidate] = [
        .init(identifier: "es.mx.default", language: "es-MX", quality: 1),
        .init(identifier: "es.es.default", language: "es-ES", quality: 1),
        .init(identifier: "nl.be.enhanced", language: "nl-BE", quality: 2),
        .init(identifier: "nl.nl.default", language: "nl-NL", quality: 1),
        .init(identifier: "ja.premium", language: "ja-JP", quality: 3),
        .init(identifier: "ja.enhanced", language: "ja-JP", quality: 2),
        .init(identifier: "en.premium", language: "en-US", quality: 3),
    ]

    @Test(arguments: [
        (StudyLanguage.spanish, "es.es.default"),   // same quality: the main region wins
        (StudyLanguage.dutch, "nl.be.enhanced"),    // better quality beats the main region
        (StudyLanguage.japanese, "ja.premium"),     // premium beats enhanced
    ])
    func picksTheBestVoice(language: StudyLanguage, expected: String) {
        #expect(VoiceSelection.best(for: language, among: Self.voices)?.identifier == expected)
    }

    @Test func noVoiceForTheLanguage() {
        let english = Self.voices.filter { $0.language.hasPrefix("en") }
        #expect(VoiceSelection.best(for: .dutch, among: english) == nil)
    }

    @Test func languageCodeParsing() {
        #expect(VoiceSelection.languageCode(of: "es-419") == "es")
        #expect(VoiceSelection.languageCode(of: "nl_NL") == "nl")
        #expect(VoiceSelection.languageCode(of: "JA-jp") == "ja")
    }

    @Test(arguments: StudyLanguage.allCases)
    func utteranceUsesAVoiceForTheLanguage(language: StudyLanguage) {
        let utterance = SpeechService.utterance(for: "texto", language: language)
        #expect(utterance.speechString == "texto")
        // The system may have no voice at all for a language; when it has one, it must match.
        if let voice = utterance.voice {
            #expect(VoiceSelection.languageCode(of: voice.language) == language.code, "Voice: \(voice.language)")
        }
    }

    // MARK: - Dictionary

    @Test func dictionaryTermIsTrimmed() {
        #expect(DictionaryLookup.normalizedTerm("  perro, ") == "perro")
        #expect(DictionaryLookup.hasDefinition(for: " ... ") == false)
    }

    #if os(macOS)
    @Test func dictionaryURLEncodesPhrases() {
        #expect(DictionaryLookup.url(for: "de hond")?.absoluteString == "dict://de%20hond")
        #expect(DictionaryLookup.url(for: "犬")?.absoluteString == "dict://%E7%8A%AC")
    }
    #endif
}
