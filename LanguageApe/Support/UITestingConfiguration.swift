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
/// - `UITEST_LANGUAGE`: `es`, `nl` or `ja` (default `es`); `none` starts at the first-launch picker.
/// - `UITEST_PACKS`: `installed` (default), `downloadable` or `unsupported`, for every language.
/// - `UITEST_TRANSLATION`: `ok` (default, `FakeTranslator`), `notInstalled` or `error`.
/// - `UITEST_SEED`: `samples` (default: one sample story per language plus a two-page Spanish
///   story) or `empty`.
/// - `UITEST_ONBOARDING`: `skip` (default, marks the first-run tips as seen) or `show`.
///
/// Data is in memory and settings live in a throwaway defaults suite, so the user's library on a
/// real device is never touched. Compiled into Debug builds only.
struct UITestingConfiguration {
    static let launchArgument = "-ui-testing"
    static let twoPageStoryTitle = "Dos páginas"

    enum Translation: String { case ok, notInstalled, error }

    var language: StudyLanguage?
    var packs: PackStatus
    var translation: Translation
    var seedSamples: Bool
    var showOnboarding = false

    static var current: UITestingConfiguration? {
        let process = ProcessInfo.processInfo
        guard process.arguments.contains(launchArgument) else { return nil }
        let env = process.environment
        let languageValue = env["UITEST_LANGUAGE"] ?? "es"
        let packs: PackStatus = switch env["UITEST_PACKS"] {
        case "downloadable": .downloadable
        case "unsupported": .unsupported
        default: .installed
        }
        return UITestingConfiguration(
            language: languageValue == "none" ? nil : StudyLanguage(rawValue: languageValue) ?? .spanish,
            packs: packs,
            translation: env["UITEST_TRANSLATION"].flatMap(Translation.init) ?? .ok,
            seedSamples: env["UITEST_SEED"] != "empty",
            showOnboarding: env["UITEST_ONBOARDING"] == "show")
    }

    func makeAppState() -> AppState {
        let suite = "technology.koru.languageape.uitesting"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        if let language { defaults.set(language.rawValue, forKey: AppState.languageKey) }
        defaults.set(!showOnboarding, forKey: AppState.onboardingKey)

        let packs = packs
        let failure: TranslationFailure? = switch translation {
        case .ok: nil
        case .notInstalled: .notInstalled
        case .error: .other("Translation failed.")
        }
        return AppState(defaults: defaults,
                        nativeLanguage: Locale.Language(identifier: "en"),
                        statusProvider: { _, _ in packs },
                        translatorFactory: { _, _ in FakeTranslator(failure: failure) })
    }

    func makeContainer() throws -> ModelContainer {
        let container = try ModelContainer.languageApe(inMemory: true)
        guard seedSamples else { return container }
        let context = container.mainContext
        for language in StudyLanguage.allCases {
            let sample = SampleStories.sample(for: language)
            let story = Story(title: sample.title, language: language)
            context.insert(story)
            story.appendPage(text: sample.text, imageData: nil)
        }
        let twoPages = Story(title: Self.twoPageStoryTitle, language: .spanish)
        twoPages.createdAt = .distantPast
        context.insert(twoPages)
        twoPages.appendPage(text: "Esta es la primera página.", imageData: Self.placeholderPhoto())
        twoPages.appendPage(text: "Esta es la segunda página.", imageData: nil)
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
        #if os(iOS)
        UIView.setAnimationsEnabled(false)
        #endif
    }
}
#endif
