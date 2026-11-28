import Foundation
import CloudKit

/// CloudKit sync (private database, custom zone, one record per reporter).
///
/// Requires a paid Apple Developer Program team: the iCloud capability is not available
/// to free "Personal Team" accounts. See README › "Turning on CloudKit".
/// Uses a custom zone + zone-changes fetch, so no queryable indexes are needed.
public final class CloudKitBackend: SyncBackend, @unchecked Sendable {
    public let name = "CloudKit"

    private static let recordType = "BatterySnapshot"
    private let zoneID = CKRecordZone.ID(zoneName: "BatteryHub", ownerName: CKCurrentUserDefaultName)
    private let container: CKContainer
    private var database: CKDatabase { container.privateCloudDatabase }

    /// Returns `nil` when the build has no CloudKit container configured.
    public init?() {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "BHCloudKitContainer") as? String,
              !id.isEmpty, !id.contains("$("),
              Self.isEnabledInBuild else {
            return nil
        }
        container = CKContainer(identifier: id)
    }

    /// `BHCloudKitEnabled` comes from the `BH_CLOUDKIT_ENABLED` build setting ("YES"/"NO").
    private static var isEnabledInBuild: Bool {
        let value = Bundle.main.object(forInfoDictionaryKey: "BHCloudKitEnabled")
        if let b = value as? Bool { return b }
        return (value as? String)?.uppercased() == "YES"
    }

    public func publish(_ snapshot: ReporterSnapshot) async throws {
        try await ensureAccount()
        try await ensureZone()
        let id = CKRecord.ID(recordName: snapshot.reporterID, zoneID: zoneID)
        let record = CKRecord(recordType: Self.recordType, recordID: id)
        record["payload"] = try JSONEncoder.batteryHub.encode(snapshot) as CKRecordValue
        record["publishedAt"] = snapshot.publishedAt as CKRecordValue
        _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
    }

    public func fetchAll() async throws -> [ReporterSnapshot] {
        try await ensureAccount()
        try await ensureZone()
        var snapshots: [ReporterSnapshot] = []
        var token: CKServerChangeToken? = nil
        var more = true
        while more {
            let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
            for (_, result) in changes.modificationResultsByID {
                guard case .success(let modification) = result,
                      let data = modification.record["payload"] as? Data,
                      let snap = try? JSONDecoder.batteryHub.decode(ReporterSnapshot.self, from: data) else { continue }
                snapshots.append(snap)
            }
            token = changes.changeToken
            more = changes.moreComing
        }
        return snapshots
    }

    private func ensureAccount() async throws {
        let status = try await container.accountStatus()
        guard status == .available else { throw SyncError.iCloudUnavailable }
    }

    private func ensureZone() async throws {
        let key = "cloudKitZoneCreated"
        if AppGroup.defaults.bool(forKey: key) { return }
        _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
        AppGroup.defaults.set(true, forKey: key)
    }
}
