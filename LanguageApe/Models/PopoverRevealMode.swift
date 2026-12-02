import Foundation

/// What the popover shows when a word (or phrase) is selected: only the study-list star and a
/// book button that reveals the translation, so learners can try to recall the meaning first, or
/// the translation and details straight away. Set in Settings › Tapping a Word.
nonisolated enum PopoverRevealMode: String, CaseIterable, Identifiable, Sendable {
    /// Star and book button only; the book reveals the translation and details.
    case hidden
    /// Translation and details right away.
    case immediate

    /// UserDefaults key, read with @AppStorage.
    static let key = "popoverRevealMode"
    /// The default for new users: try to recall first.
    static let `default` = PopoverRevealMode.hidden

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .hidden: "Hide until I tap the book"
        case .immediate: "Show translation right away"
        }
    }
}
