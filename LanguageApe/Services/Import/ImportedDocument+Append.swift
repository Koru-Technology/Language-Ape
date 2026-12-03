import Foundation

extension ImportedDocument {
    /// Add another document's pages (several files imported at once). The first title wins.
    nonisolated mutating func append(_ other: ImportedDocument) {
        if title?.isEmpty ?? true { title = other.title }
        pages += other.pages
    }
}
