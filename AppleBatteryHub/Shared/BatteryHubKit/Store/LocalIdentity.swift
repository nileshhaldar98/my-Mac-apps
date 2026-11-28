import Foundation

/// Stable identity for *this* device, shared with its widgets through the App Group.
public enum LocalIdentity {
    private static let idKey = "localReporterID"
    private static let nameKey = "localDisplayName"

    public static var platformTag: String {
        #if os(macOS)
        return "mac"
        #else
        return "ios"
        #endif
    }

    /// e.g. `mac-6F1C…` / `ios-0A93…`. Generated once and kept forever.
    public static var reporterID: String {
        if let id = AppGroup.defaults.string(forKey: idKey) { return id }
        let id = "\(platformTag)-\(UUID().uuidString)"
        AppGroup.defaults.set(id, forKey: idKey)
        return id
    }

    /// Optional user-chosen name ("Nilesh's iPhone"). iOS 16+ no longer exposes the real
    /// device name to apps, so the iOS app lets the user type it once.
    public static var customName: String? {
        get {
            let n = AppGroup.defaults.string(forKey: nameKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (n?.isEmpty ?? true) ? nil : n
        }
        set { AppGroup.defaults.set(newValue, forKey: nameKey) }
    }
}

/// How battery data travels between devices.
public enum SyncMode: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Free: JSON files in an iCloud Drive folder. Works with a free Apple ID.
    case iCloudDrive
    /// CloudKit private database. Requires a paid Apple Developer Program membership.
    case cloudKit
    /// Local only.
    case off

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .iCloudDrive: return "iCloud Drive (free)"
        case .cloudKit:    return "CloudKit"
        case .off:         return "Bluetooth only"
        }
    }

    public static var current: SyncMode {
        // Bluetooth only (no iCloud) unless CloudKit is explicitly chosen.
        get {
            let stored = SyncMode(rawValue: AppGroup.defaults.string(forKey: "syncMode") ?? "") ?? .off
            return stored == .iCloudDrive ? .off : stored
        }
        set { AppGroup.defaults.set(newValue.rawValue, forKey: "syncMode") }
    }
}
