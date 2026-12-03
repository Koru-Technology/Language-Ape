import CloudKit
import Foundation

/// iCloud sync settings. The container comes from the `LanguageApeCloudKitContainer` Info.plist key
/// (the `CLOUDKIT_CONTAINER` build setting). Builds without iCloud entitlements (ad-hoc signed, CI)
/// set it empty, and the app then keeps everything on the device.
nonisolated enum CloudSync {
    static let infoKey = "LanguageApeCloudKitContainer"

    /// The CloudKit container, or nil when this build doesn't sync or is running tests.
    static var containerIdentifier: String? {
        guard !RuntimeMode.isTesting,
              let identifier = Bundle.main.object(forInfoDictionaryKey: infoKey) as? String,
              !identifier.isEmpty
        else { return nil }
        return identifier
    }

    static var isEnabled: Bool { containerIdentifier != nil }

    enum Status: Equatable {
        case unavailable      // this build doesn't sync
        case checking
        case syncing
        case signedOut
        case restricted
        case error(String)
    }

    /// The iCloud account's state, for Settings.
    static func status() async -> Status {
        guard let identifier = containerIdentifier else { return .unavailable }
        do {
            switch try await CKContainer(identifier: identifier).accountStatus() {
            case .available: return .syncing
            case .noAccount: return .signedOut
            case .restricted: return .restricted
            case .temporarilyUnavailable: return .error("iCloud is temporarily unavailable.")
            case .couldNotDetermine: return .error("Couldn't check your iCloud account.")
            @unknown default: return .error("Couldn't check your iCloud account.")
            }
        } catch {
            return .error(error.localizedDescription)
        }
    }
}
