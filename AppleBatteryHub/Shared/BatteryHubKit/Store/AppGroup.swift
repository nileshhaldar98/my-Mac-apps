import Foundation
#if os(macOS)
import Security
#endif

/// Shared container used by each app and its widget extension.
///
/// iOS:   `group.<prefix>.batteryhub` (read from Info.plist key `BHAppGroupIdentifier`).
/// macOS: `<TeamID>.<prefix>.batteryhub` (team-prefixed so macOS 15+ doesn't show a
///        "wants to access data from other apps" prompt). Read straight from the
///        signed entitlements, so there is nothing to keep in sync by hand.
public enum AppGroup {
    public static let identifier: String? = {
        #if os(macOS)
        if let task = SecTaskCreateFromSelf(nil),
           let value = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil),
           let groups = value as? [String],
           let first = groups.first {
            return first
        }
        #endif
        if let id = Bundle.main.object(forInfoDictionaryKey: "BHAppGroupIdentifier") as? String,
           !id.isEmpty, !id.contains("$(") {
            return id
        }
        return nil
    }()

    /// Root of the shared container. Falls back to Application Support so the app
    /// still works (without widgets) if signing/App Group setup is incomplete.
    public static let containerURL: URL = {
        let fm = FileManager.default
        if let id = identifier, let url = fm.containerURL(forSecurityApplicationGroupIdentifier: id) {
            return url
        }
        let fallback = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BatteryHub", isDirectory: true)
        try? fm.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }()

    public static let defaults: UserDefaults = {
        if let id = identifier, let d = UserDefaults(suiteName: id) { return d }
        return .standard
    }()

    public static var isConfigured: Bool {
        guard let id = identifier else { return false }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil
    }
}
