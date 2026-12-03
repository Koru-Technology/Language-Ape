#if DEBUG
import CoreGraphics
import Foundation
import SwiftData
#if os(iOS)
import UIKit
#endif

/// Launch-time setup for UI tests, so they run against known data without real translation packs.
///
/// Enabled by the `-ui-testing` launch argument. Options come from environment variables:
/// - `UITEST_PACKS`: `installed` (default), `downloadable` or `unsupported`: the Dutch pack's status.
/// - `UITEST_TRANSLATION`: `ok` (default, `FakeTranslator`), `notInstalled` or `error`.
/// - `UITEST_SEED`: `samples` (default: the Dutch sample stories plus a two-page story whose first
///   page has a placeholder photo) or `empty`.
/// - `UITEST_ONBOARDING`: `skip` (default, marks the first-run tips as seen) or `show`.
/// - `UITEST_REVEAL`: `immediate` (default, the popover shows the translation right away) or `hidden`
///   (star and book button only until the book is tapped).
/// - `UITEST_WORDS`: `none` (default) or `progress`: a Study List with "fiets", known from Anki
///   (30-day interval), and "strand", still being learned (3 days).
///
/// Data is in memory and settings live in a throwaway defaults suite, so the user's library on a
/// real device is never touched. Compiled into Debug builds only.
struct UITestingConfiguration {
    static let launchArgument = "-ui-testing"
    static let twoPageStoryTitle = "Twee pagina's"

    enum Translation: String { case ok, notInstalled, error }

    var packs: PackStatus
    var translation: Translation
    var seedSamples: Bool
    var showOnboarding = false
    var revealMode: PopoverRevealMode = .immediate
    var seedStudyProgress = false

    static var current: UITestingConfiguration? {
        let process = ProcessInfo.processInfo
        guard process.arguments.contains(launchArgument) else { return nil }
        let env = process.environment
        let packs: PackStatus = switch env["UITEST_PACKS"] {
        case "downloadable": .downloadable
        case "unsupported": .unsupported
        default: .installed
        }
        return UITestingConfiguration(
            packs: packs,
            translation: env["UITEST_TRANSLATION"].flatMap(Translation.init) ?? .ok,
            seedSamples: env["UITEST_SEED"] != "empty",
            showOnboarding: env["UITEST_ONBOARDING"] == "show",
            revealMode: env["UITEST_REVEAL"].flatMap(PopoverRevealMode.init(rawValue:)) ?? .immediate,
            seedStudyProgress: env["UITEST_WORDS"] == "progress")
    }

    func makeAppState() -> AppState {
        let suite = "technology.koru.language-ape.uitesting"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        defaults.set(!showOnboarding, forKey: AppState.onboardingKey)

        let packs = packs
        let failure: TranslationFailure? = switch translation {
        case .ok: nil
        case .notInstalled: .notInstalled
        case .error: .other("Translation failed.")
        }
        return AppState(defaults: defaults,
                        translationTarget: Locale.Language(identifier: "en"),
                        statusProvider: { _ in packs },
                        translatorFactory: { _ in FakeTranslator(failure: failure) })
    }

    func makeContainer() throws -> ModelContainer {
        let container = try ModelContainer.languageApe(inMemory: true)
        let context = container.mainContext
        if seedStudyProgress {
            for (term, translation, interval) in [("fiets", "bike", 30), ("strand", "beach", 3)] {
                let word = SavedWord(term: term, translation: translation, context: "", storyID: nil)
                word.ankiIntervalDays = interval
                context.insert(word)
            }
            try context.save()
        }
        guard seedSamples else { return container }
        for (offset, sample) in SampleStories.all.enumerated() {
            let story = Story(title: sample.title)
            story.createdAt = Date.now.addingTimeInterval(-Double(offset))   // first sample is newest
            context.insert(story)
            story.appendPage(text: sample.text, imageData: nil)
        }
        let twoPages = Story(title: Self.twoPageStoryTitle)
        twoPages.createdAt = .distantPast
        context.insert(twoPages)
        twoPages.appendPage(text: "Dit is de eerste pagina.", imageData: Self.placeholderPhoto())
        twoPages.appendPage(text: "Dit is de tweede pagina.", imageData: nil)
        try context.save()
        return container
    }

    /// A plain page-coloured JPEG standing in for a captured photo (page 1 of the two-page story).
    static func placeholderPhoto() -> Data? {
        let size = CGSize(width: 600, height: 800)
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 0.96, green: 0.94, blue: 0.88, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(CGColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1))
        for line in 0..<12 {   // grey bars suggesting lines of text
            context.fill(CGRect(x: 60, y: 680 - CGFloat(line) * 50, width: line % 4 == 3 ? 300 : 480, height: 14))
        }
        return context.makeImage().flatMap { PageImageProcessing.jpegData(from: $0) }
    }

    func applyGlobalSettings() {
        // Appearance settings live in standard defaults (@AppStorage); start every UI test from the defaults.
        for key in [ReaderAppearance.Key.theme, ReaderAppearance.Key.font, KnownWords.thresholdKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        UserDefaults.standard.set(revealMode.rawValue, forKey: PopoverRevealMode.key)
        #if os(iOS)
        UIView.setAnimationsEnabled(false)
        #endif
    }
}
#endif
