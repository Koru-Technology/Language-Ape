import CoreGraphics
import Foundation
import ImageIO
import Vision

nonisolated enum TextRecognizerError: LocalizedError {
    case unreadableImage
    case noTextFound

    var errorDescription: String? {
        switch self {
        case .unreadableImage: "The image couldn't be read."
        case .noTextFound: "No text was found on this page."
        }
    }
}

/// On-device OCR with Vision.
nonisolated enum TextRecognizer {
    /// Recognize one page and return its text, with paragraphs separated by a blank line.
    /// `@concurrent` so OCR never runs on the caller's (main) actor.
    @concurrent
    static func recognize(imageData: Data, language: StudyLanguage) async throws -> String {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw TextRecognizerError.unreadableImage
        }
        let orientation = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])?[
            kCGImagePropertyOrientation] as? UInt32
        return try await recognize(
            image: image,
            orientation: orientation.flatMap(CGImagePropertyOrientation.init(rawValue:)),
            language: language)
    }

    @concurrent
    static func recognize(image: CGImage, orientation: CGImagePropertyOrientation? = nil,
                          language: StudyLanguage) async throws -> String {
        let separator = language.usesSpaces ? " " : ""

        // Preferred: the document request, which finds paragraphs itself.
        var request = RecognizeDocumentsRequest()
        request.textRecognitionOptions.recognitionLanguages = [language.localeLanguage]
        request.textRecognitionOptions.automaticallyDetectLanguage = false
        request.textRecognitionOptions.useLanguageCorrection = true
        if let observations = try? await request.perform(on: image, orientation: orientation) {
            let paragraphs = observations.flatMap { observation in
                observation.document.paragraphs.map { paragraph in
                    ParagraphAssembler.joinLines(
                        paragraph.lines.map { $0.topCandidates(1).first?.string ?? "" },
                        joinHyphens: language.usesSpaces,
                        separator: separator)
                }
            }.filter { !$0.isEmpty }
            if !paragraphs.isEmpty {
                return paragraphs.joined(separator: "\n\n")
            }
        }

        // Fallback: plain line recognition, grouped into paragraphs by line spacing.
        // `.accurate` occasionally returns nothing for clean, large text, so retry with `.fast`.
        for level in [RecognizeTextRequest.RecognitionLevel.accurate, .fast] {
            // `.fast` may not support every language (e.g. Japanese), so its errors are ignored.
            let lines = level == .accurate
                ? try await recognizeLines(image: image, orientation: orientation, language: language, level: level)
                : (try? await recognizeLines(image: image, orientation: orientation, language: language, level: level)) ?? []
            let paragraphs = ParagraphAssembler.paragraphs(
                from: lines, joinHyphens: language.usesSpaces, separator: separator)
            if !paragraphs.isEmpty { return paragraphs.joined(separator: "\n\n") }
        }
        throw TextRecognizerError.noTextFound
    }

    private static func recognizeLines(image: CGImage, orientation: CGImagePropertyOrientation?,
                                       language: StudyLanguage,
                                       level: RecognizeTextRequest.RecognitionLevel) async throws -> [RecognizedLine] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = level
        request.recognitionLanguages = [language.localeLanguage]
        request.usesLanguageCorrection = level == .accurate
        let observations = try await request.perform(on: image, orientation: orientation)
        return observations.compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return RecognizedLine(text: text, box: observation.boundingBox.cgRect)
        }
    }
}
