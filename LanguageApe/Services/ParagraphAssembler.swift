import CoreGraphics
import Foundation

/// A recognized line of text in normalized image coordinates (origin bottom-left, like Vision).
nonisolated struct RecognizedLine: Sendable, Equatable {
    var text: String
    var box: CGRect
}

/// Joins OCR lines into paragraphs and joins words split by a hyphen at the end of a line.
nonisolated enum ParagraphAssembler {
    /// Group lines into paragraphs using the vertical gaps between them.
    static func paragraphs(from lines: [RecognizedLine], joinHyphens: Bool, separator: String) -> [String] {
        let sorted = lines
            .filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.box.maxY > $1.box.maxY }   // top of page first
        guard !sorted.isEmpty else { return [] }

        let heights = sorted.map(\.box.height).sorted()
        let medianHeight = heights[heights.count / 2]

        var groups: [[String]] = [[sorted[0].text]]
        for (previous, line) in zip(sorted, sorted.dropFirst()) {
            let gap = previous.box.minY - line.box.maxY
            if gap > medianHeight * 1.5 {
                groups.append([line.text])
            } else {
                groups[groups.count - 1].append(line.text)
            }
        }
        return groups.map { joinLines($0, joinHyphens: joinHyphens, separator: separator) }
    }

    /// Join the lines of one paragraph. With `joinHyphens`, "Ams-" + "terdam" becomes "Amsterdam".
    static func joinLines(_ lines: [String], joinHyphens: Bool, separator: String) -> String {
        var result = ""
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if result.isEmpty {
                result = line
            } else if joinHyphens, endsWithSplitWord(result), line.first?.isLowercase == true {
                result.removeLast()
                result += line
            } else {
                result += separator + line
            }
        }
        return result
    }

    private static func endsWithSplitWord(_ text: String) -> Bool {
        guard let last = text.last, last == "-" || last == "\u{00AD}" else { return false }
        let beforeHyphen = text.dropLast().last
        return beforeHyphen?.isLetter == true
    }
}
