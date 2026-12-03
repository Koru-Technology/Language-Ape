import Foundation

/// When a Study List word counts as known rather than still being learned.
nonisolated enum KnownWords {
    /// UserDefaults key (read with @AppStorage, synced by `SettingsSync`): the Anki interval, in
    /// days, from which a word counts as known.
    static let thresholdKey = "knownThresholdDays"
    /// Anki calls a card "mature" from 21 days.
    static let defaultThreshold = 21
    static let thresholdRange = 1...365

    /// The learner's own choice wins; otherwise a word is known once Anki's interval reaches the threshold.
    static func isKnown(override: Bool?, intervalDays: Int?, thresholdDays: Int) -> Bool {
        if let override { return override }
        guard let intervalDays else { return false }
        return intervalDays >= max(thresholdDays, thresholdRange.lowerBound)
    }
}

/// The Study List's filter.
nonisolated enum StudyListFilter: String, CaseIterable, Identifiable, Sendable {
    case learning, known, all

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .learning: "Learning"
        case .known: "Known"
        case .all: "All"
        }
    }

    func includes(isKnown: Bool) -> Bool {
        switch self {
        case .learning: !isKnown
        case .known: isKnown
        case .all: true
        }
    }
}
