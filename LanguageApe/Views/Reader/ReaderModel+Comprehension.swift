import Foundation

extension ReaderModel {
    /// How much of the current page the learner understands (0...1), shown as "N% Comprehension"
    /// under the page: every word counts as understood except words on the study list, which are
    /// the ones still being learned. Nil when the page has no words.
    var comprehension: Double? {
        Self.comprehension(of: page, highlighted: highlighted)
    }

    /// 1 − (word tokens in `highlighted` ÷ all word tokens on `page`). `highlighted` may include the
    /// spaces inside saved phrases; only words count.
    nonisolated static func comprehension(of page: ReaderPage?, highlighted: Set<Int>) -> Double? {
        guard let page else { return nil }
        let words = page.wordIndices
        guard !words.isEmpty else { return nil }
        let studying = words.reduce(0) { $0 + (highlighted.contains($1) ? 1 : 0) }
        return 1 - Double(studying) / Double(words.count)
    }

    /// "42%": the rounded percentage.
    nonisolated static func percentText(_ fraction: Double) -> String {
        "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
    }
}
