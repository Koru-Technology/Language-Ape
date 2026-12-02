import SwiftUI
import Testing
@testable import LanguageApe

struct ReaderAppearanceTests {
    @Test func defaultsWithNoSettings() {
        let appearance = ReaderAppearance.resolve(globalTheme: "", globalFont: "", storyTheme: nil, storyFont: nil)
        #expect(appearance == ReaderAppearance(theme: .system, font: .newYork))
    }

    @Test func globalSettingApplies() {
        let appearance = ReaderAppearance.resolve(globalTheme: "book", globalFont: "sanFrancisco",
                                                  storyTheme: nil, storyFont: nil)
        #expect(appearance.theme == .book)
        #expect(appearance.font == .sanFrancisco)
    }

    @Test func storyOverrideWins() {
        let appearance = ReaderAppearance.resolve(globalTheme: "book", globalFont: "sanFrancisco",
                                                  storyTheme: "dark", storyFont: "rounded")
        #expect(appearance == ReaderAppearance(theme: .dark, font: .rounded))
    }

    @Test func overridesAreIndependent() {
        let appearance = ReaderAppearance.resolve(globalTheme: "light", globalFont: "newYork",
                                                  storyTheme: "book", storyFont: nil)
        #expect(appearance == ReaderAppearance(theme: .book, font: .newYork))
    }

    @Test func unknownValuesFallBack() {
        let appearance = ReaderAppearance.resolve(globalTheme: "not-a-theme", globalFont: "not-a-font",
                                                  storyTheme: "removed-theme", storyFont: "removed-font")
        #expect(appearance == ReaderAppearance(theme: .system, font: .newYork))
        let fromGlobal = ReaderAppearance.resolve(globalTheme: "dark", globalFont: "rounded",
                                                  storyTheme: "removed-theme", storyFont: "removed-font")
        #expect(fromGlobal == ReaderAppearance(theme: .dark, font: .rounded))
    }

    @Test func themesSetColorScheme() {
        #expect(ReaderTheme.system.colorScheme == nil)
        #expect(ReaderTheme.light.colorScheme == .light)
        #expect(ReaderTheme.book.colorScheme == .light)
        #expect(ReaderTheme.dark.colorScheme == .dark)
    }

    @Test func bookThemeIsYellowedPageWithNearBlackText() {
        #expect(ReaderTheme.book.pageBackground != ReaderTheme.light.pageBackground)
        #expect(ReaderTheme.book.textColor != Color.primary)
    }

    @Test func systemFontsAreAlwaysAvailable() {
        let available = ReaderFont.available
        #expect(available.contains(.newYork))
        #expect(available.contains(.sanFrancisco))
        #expect(available.contains(.rounded))
        #expect(available.count >= 5, "Only \(available.map(\.displayName)) installed")
    }

    @Test func storiesStartWithoutOverrides() {
        let story = Story(title: "x")
        #expect(story.themeOverride == nil)
        #expect(story.fontOverride == nil)
    }
}
