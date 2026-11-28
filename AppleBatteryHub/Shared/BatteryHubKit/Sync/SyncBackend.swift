import Foundation

/// Transport for battery snapshots between devices on the same Apple ID.
/// Each device publishes only its own snapshot and reads everyone else's.
public protocol SyncBackend: Sendable {
    var name: String { get }
    func publish(_ snapshot: ReporterSnapshot) async throws
    func fetchAll() async throws -> [ReporterSnapshot]
}

public enum SyncError: LocalizedError {
    case folderNotChosen
    case folderUnavailable(String)
    case cloudKitNotConfigured
    case iCloudUnavailable

    public var errorDescription: String? {
        switch self {
        case .folderNotChosen:
            return "Choose the \"Battery Hub\" folder in iCloud Drive (Settings › Sync)."
        case .folderUnavailable(let path):
            return "Can't reach the iCloud Drive folder at \(path). Is iCloud Drive turned on?"
        case .cloudKitNotConfigured:
            return "CloudKit isn't enabled for this build. It needs a paid Apple Developer Program team."
        case .iCloudUnavailable:
            return "You're not signed in to iCloud on this device."
        }
    }
}
