import Foundation

/// The original photo of each page, kept as a local file named after the page's `id`.
///
/// Photos stay out of SwiftData so they never sync through iCloud: they stay on the device that
/// scanned them, and a page synced from another device simply has no photo. `StoryPage.imageData`
/// reads and writes through `shared`.
nonisolated final class PageImageStore: @unchecked Sendable {
    /// Application Support/PageImages, or a throwaway folder while hosting tests or in UI-testing mode.
    static let shared = PageImageStore(directory: defaultDirectory)

    let directory: URL
    private let cache = NSCache<NSUUID, NSData>()

    init(directory: URL) {
        self.directory = directory
        cache.countLimit = 40
    }

    func data(for pageID: UUID) -> Data? {
        if let cached = cache.object(forKey: pageID as NSUUID) { return cached as Data }
        guard let data = try? Data(contentsOf: url(for: pageID)) else { return nil }
        cache.setObject(data as NSData, forKey: pageID as NSUUID)
        return data
    }

    /// Store `data` for the page, or remove its photo when `data` is nil.
    func save(_ data: Data?, for pageID: UUID) {
        guard let data else { return delete(for: pageID) }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url(for: pageID), options: .atomic)
            cache.setObject(data as NSData, forKey: pageID as NSUUID)
        } catch {
            assertionFailure("Couldn't save page photo: \(error)")
        }
    }

    func delete(for pageID: UUID) {
        cache.removeObject(forKey: pageID as NSUUID)
        try? FileManager.default.removeItem(at: url(for: pageID))
    }

    /// Every page ID with a stored photo.
    func storedPageIDs() -> Set<UUID> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return Set(names.compactMap { name in
            name.hasSuffix(".jpg") ? UUID(uuidString: String(name.dropLast(4))) : nil
        })
    }

    /// Delete photos whose page no longer exists (deleted here, or on another device).
    func removeOrphans(keeping pageIDs: Set<UUID>) {
        for id in storedPageIDs().subtracting(pageIDs) { delete(for: id) }
    }

    private func url(for pageID: UUID) -> URL {
        directory.appending(path: "\(pageID.uuidString).jpg")
    }

    private static var defaultDirectory: URL {
        if RuntimeMode.isTesting {
            return FileManager.default.temporaryDirectory.appending(path: "LanguageApe-PageImages-\(UUID().uuidString)")
        }
        return URL.applicationSupportDirectory.appending(path: "PageImages")
    }
}

/// Whether the app is running for real, hosting unit tests, or in UI-testing mode.
nonisolated enum RuntimeMode {
    static var isHostingUnitTests: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil || environment["XCTestBundlePath"] != nil
    }

    static var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains("-ui-testing")
    }

    /// Tests never touch the user's library, photos, settings or iCloud.
    static var isTesting: Bool { isHostingUnitTests || isUITesting }
}
