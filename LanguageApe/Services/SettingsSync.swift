import Foundation

/// The bits of `NSUbiquitousKeyValueStore` that `SettingsSync` uses, so tests can substitute one.
protocol KeyValueStore: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    @discardableResult func synchronize() -> Bool
}

extension NSUbiquitousKeyValueStore: KeyValueStore {}

/// Syncs the global reading settings (theme, font, what a tap shows, when a word counts as known)
/// through iCloud key-value storage.
/// Text size stays per device: what reads well on a Mac is too big on an iPhone.
///
/// Settings live in UserDefaults (where `@AppStorage` reads them); this mirrors the synced keys both
/// ways. At start, iCloud's values win when there are any, so a new device picks up the learner's
/// settings; otherwise this device's are uploaded.
@MainActor
final class SettingsSync {
    static let syncedKeys = [ReaderAppearance.Key.theme, ReaderAppearance.Key.font, PopoverRevealMode.key,
                             KnownWords.thresholdKey]

    private let defaults: UserDefaults
    private let cloud: any KeyValueStore
    private var observers: [any NSObjectProtocol] = []

    init(defaults: UserDefaults = .standard, cloud: any KeyValueStore = NSUbiquitousKeyValueStore.default) {
        self.defaults = defaults
        self.cloud = cloud
    }

    func start() {
        cloud.synchronize()
        for key in Self.syncedKeys {
            if cloud.object(forKey: key) != nil { pull(key) } else { push(key) }
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main
        ) { [weak self] note in
            let keys = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String]
            MainActor.assumeIsolated { self?.cloudChanged(keys: keys) }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: defaults, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.localChanged() }
        })
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
    }

    /// Another device changed settings.
    func cloudChanged(keys: [String]?) {
        for key in keys ?? Self.syncedKeys where Self.syncedKeys.contains(key) { pull(key) }
    }

    /// This device changed a setting (or anything else in UserDefaults).
    func localChanged() {
        Self.syncedKeys.forEach(push)
    }

    private func pull(_ key: String) {
        let value = cloud.object(forKey: key)
        guard !Self.same(value, defaults.object(forKey: key)) else { return }
        defaults.set(value, forKey: key)
    }

    private func push(_ key: String) {
        let value = defaults.object(forKey: key)
        guard !Self.same(value, cloud.object(forKey: key)) else { return }
        cloud.set(value, forKey: key)
    }

    /// Property-list values (strings, numbers) compared by value, so a setting doesn't echo back.
    private static func same(_ a: Any?, _ b: Any?) -> Bool {
        switch (a as? NSObject, b as? NSObject) {
        case (nil, nil): true
        case let (a?, b?): a.isEqual(b)
        default: false
        }
    }
}
