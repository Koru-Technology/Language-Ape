import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
import CoreServices
#endif

/// Apple's built-in dictionaries (including the bilingual Spanish, Dutch and Japanese ones the user
/// has enabled), for the popover's "Look Up" button.
///
/// - iOS: `hasDefinition` asks `UIReferenceLibraryViewController`; `present` shows the definition.
/// - macOS: `hasDefinition` asks Dictionary Services; `open` shows the term in the Dictionary app.
enum DictionaryLookup {
    static func normalizedTerm(_ term: String) -> String {
        term.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    /// Whether any enabled dictionary has an entry for `term`.
    static func hasDefinition(for term: String) -> Bool {
        let term = normalizedTerm(term)
        guard !term.isEmpty else { return false }
        #if DEBUG
        // UI tests can't rely on which dictionaries a simulator has downloaded.
        switch ProcessInfo.processInfo.environment["UITEST_DICTIONARY"] {
        case "always": return true
        case "never": return false
        default: break
        }
        #endif
        #if os(iOS)
        return UIReferenceLibraryViewController.dictionaryHasDefinition(forTerm: term)
        #else
        let range = CFRange(location: 0, length: (term as NSString).length)
        return DCSCopyTextDefinition(nil, term as CFString, range)?.takeRetainedValue() != nil
        #endif
    }

    #if os(macOS)
    /// Open `term` in the Dictionary app.
    static func open(_ term: String) {
        if let url = url(for: term) { NSWorkspace.shared.open(url) }
    }

    /// `dict://<term>`, percent-encoded so phrases and accented or Japanese text survive.
    static func url(for term: String) -> URL? {
        let encoded = normalizedTerm(term).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
        return encoded.flatMap { URL(string: "dict://\($0)") }
    }
    #endif
}

#if os(iOS)
extension DictionaryLookup {
    /// Present the system dictionary page for `term` over the frontmost view controller.
    /// (Presented through UIKit because a SwiftUI sheet attached inside the reader's popover overlay
    /// doesn't present.)
    static func present(_ term: String) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        guard var top = window?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let controller = UIReferenceLibraryViewController(term: normalizedTerm(term))
        top.present(controller, animated: true)
    }
}
#endif
