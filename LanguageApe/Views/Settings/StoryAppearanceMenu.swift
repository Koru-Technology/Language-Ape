import SwiftUI

/// Menu items that set one story's theme and font ("Use Default" clears the override).
/// Used in the reader's Appearance menu and the library's context menu.
struct StoryAppearanceMenu: View {
    @Bindable var story: Story
    @AppStorage(ReaderAppearance.Key.theme) private var globalTheme = ReaderAppearance.defaultTheme.rawValue
    @AppStorage(ReaderAppearance.Key.font) private var globalFont = ReaderAppearance.defaultFont.rawValue

    private var defaults: ReaderAppearance {
        ReaderAppearance.resolve(globalTheme: globalTheme, globalFont: globalFont, storyTheme: nil, storyFont: nil)
    }

    var body: some View {
        Picker(selection: $story.themeOverride) {
            Text("Default (\(defaults.theme.displayName))").tag(String?.none)
            // "Match System" isn't offered per story: it would just mean "use the default".
            ForEach(ReaderTheme.allCases.filter { $0 != .system }) { theme in
                Text(theme.displayName).tag(Optional(theme.rawValue))
            }
        } label: {
            Label("Theme", systemImage: "circle.lefthalf.filled")
        }
        .pickerStyle(.menu)
        Picker(selection: $story.fontOverride) {
            Text("Default (\(defaults.font.displayName))").tag(String?.none)
            ForEach(ReaderFont.available) { font in
                Text(font.displayName).tag(Optional(font.rawValue))
            }
        } label: {
            Label("Font", systemImage: "textformat")
        }
        .pickerStyle(.menu)
    }
}
