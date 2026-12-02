import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The reading theme. The global choice (Settings) also sets the app's light/dark appearance;
/// a story can override it for its reader.
nonisolated enum ReaderTheme: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark, book

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: "Match System"
        case .light: "Light"
        case .dark: "Dark"
        case .book: "Book"
        }
    }

    /// The color scheme the theme forces, or nil to follow the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light, .book: .light
        case .dark: .dark
        }
    }

    /// The reader page's background. Book is a slightly yellowed page; the others use the system's.
    var pageBackground: Color {
        switch self {
        case .book: Color(red: 0.965, green: 0.937, blue: 0.867)   // #F6EFDD
        case .system, .light, .dark: Color.readerSystemBackground
        }
    }

    /// The reader's text color. Book uses a warm near-black.
    var textColor: Color {
        switch self {
        case .book: Color(red: 0.11, green: 0.10, blue: 0.09)       // #1C1A17
        case .system, .light, .dark: Color.primary
        }
    }

    /// Secondary text (page numbers) on this theme's page.
    var secondaryTextColor: Color {
        switch self {
        case .book: Color(red: 0.38, green: 0.34, blue: 0.29)
        case .system, .light, .dark: Color.secondary
        }
    }
}

/// The reading font. Only fonts that ship with iOS and macOS; `available` filters out any a device lacks.
nonisolated enum ReaderFont: String, CaseIterable, Identifiable, Sendable {
    case newYork, sanFrancisco, rounded, georgia, palatino, charter, iowan, avenir

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .newYork: "New York"
        case .sanFrancisco: "San Francisco"
        case .rounded: "SF Rounded"
        case .georgia: "Georgia"
        case .palatino: "Palatino"
        case .charter: "Charter"
        case .iowan: "Iowan Old Style"
        case .avenir: "Avenir Next"
        }
    }

    /// PostScript name of a bundled system font; nil for the system font designs.
    var postScriptName: String? {
        switch self {
        case .newYork, .sanFrancisco, .rounded: nil
        case .georgia: "Georgia"
        case .palatino: "Palatino-Roman"
        case .charter: "Charter-Roman"
        case .iowan: "IowanOldStyle-Roman"
        case .avenir: "AvenirNext-Regular"
        }
    }

    func font(size: Double) -> Font {
        switch self {
        case .newYork: .system(size: size, design: .serif)
        case .sanFrancisco: .system(size: size)
        case .rounded: .system(size: size, design: .rounded)
        default: .custom(postScriptName ?? "", fixedSize: size)
        }
    }

    var isInstalled: Bool {
        guard let name = postScriptName else { return true }
        #if os(iOS)
        return UIFont(name: name, size: 12) != nil
        #else
        return NSFont(name: name, size: 12) != nil
        #endif
    }

    /// The fonts this device has, in menu order.
    static var available: [ReaderFont] { allCases.filter(\.isInstalled) }
}

/// The theme and font a reader uses: a story's own choice, else the global setting.
nonisolated struct ReaderAppearance: Equatable, Sendable {
    /// UserDefaults keys for the global settings (read with @AppStorage).
    enum Key {
        static let theme = "readerTheme"
        static let font = "readerFont"
        static let fontSize = "readerFontSize"
    }

    static let defaultTheme = ReaderTheme.system
    static let defaultFont = ReaderFont.newYork

    var theme: ReaderTheme
    var font: ReaderFont

    /// A story override wins; unknown or uninstalled values fall back to the global choice, then the default.
    static func resolve(globalTheme: String, globalFont: String,
                        storyTheme: String?, storyFont: String?) -> ReaderAppearance {
        let theme = storyTheme.flatMap(ReaderTheme.init(rawValue:))
            ?? ReaderTheme(rawValue: globalTheme) ?? defaultTheme
        let font = [storyFont, globalFont].lazy
            .compactMap { $0.flatMap(ReaderFont.init(rawValue:)) }
            .first { $0.isInstalled } ?? defaultFont
        return ReaderAppearance(theme: theme, font: font)
    }
}

extension Color {
    nonisolated static var readerSystemBackground: Color {
        #if os(iOS)
        Color(uiColor: .systemBackground)
        #else
        Color(nsColor: .textBackgroundColor)
        #endif
    }
}
