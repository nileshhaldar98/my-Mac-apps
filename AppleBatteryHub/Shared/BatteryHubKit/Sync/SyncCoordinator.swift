import Foundation
import WidgetKit

public struct SyncResult: Sendable {
    public var published: Bool
    public var remoteChanged: Bool
    public var error: String?
}

/// Publishes this device's snapshot, pulls everyone else's, updates the shared cache
/// and asks WidgetKit to redraw. Used by both apps, the App Intents and background tasks.
public actor SyncCoordinator {
    public static let shared = SyncCoordinator()

    private var lastPublishFingerprint: String?
    private var lastPublishDate: Date?
    private var lastWidgetFingerprint: String?
    private var lastWidgetReload = Date.distantPast

    /// Minimum gap between two uploads whose values didn't change.
    public var heartbeatInterval: TimeInterval = 10 * 60

    public init() {}

    public func backend() -> SyncBackend? {
        switch SyncMode.current {
        case .iCloudDrive: return ICloudDriveBackend()
        case .cloudKit:    return CloudKitBackend()
        case .off:         return nil
        }
    }

    /// - Parameters:
    ///   - local: fresh snapshot of this device, or `nil` to only pull.
    ///   - force: upload even if nothing changed.
    @discardableResult
    public func sync(local: ReporterSnapshot?, force: Bool = false) async -> SyncResult {
        let store = BatteryStore.shared
        var result = SyncResult(published: false, remoteChanged: false, error: nil)

        if let local { store.save(local) }

        guard SyncMode.current != .off else {
            reloadWidgetsIfChanged()
            return result
        }
        guard let backend = backend() else {
            result.error = SyncError.cloudKitNotConfigured.localizedDescription
            store.lastSyncError = result.error
            reloadWidgetsIfChanged()
            return result
        }

        do {
            if let local, force || shouldPublish(local) {
                try await backend.publish(local)
                lastPublishFingerprint = fingerprint(local)
                lastPublishDate = .now
                result.published = true
            }
            let remote = try await backend.fetchAll()
            result.remoteChanged = store.merge(remote: remote, localReporterID: LocalIdentity.reporterID)
            store.lastSyncDate = .now
            store.lastSyncError = nil
        } catch {
            result.error = error.localizedDescription
            store.lastSyncError = result.error
        }

        reloadWidgetsIfChanged()
        return result
    }

    /// Widget redraws are rationed by the system, so spend them only on visible changes
    /// (plus a 15-minute refresh so ages stay right).
    public func reloadWidgetsIfChanged() {
        let fingerprint = BatteryStore.shared.allDevices().displayFingerprint
        guard fingerprint != lastWidgetFingerprint || Date.now.timeIntervalSince(lastWidgetReload) > 900 else { return }
        lastWidgetFingerprint = fingerprint
        lastWidgetReload = .now
        reloadWidgets()
    }

    public nonisolated func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Throttling

    private func shouldPublish(_ s: ReporterSnapshot) -> Bool {
        guard let last = lastPublishDate else { return true }
        if fingerprint(s) != lastPublishFingerprint { return true }
        return Date.now.timeIntervalSince(last) > heartbeatInterval
    }

    private func fingerprint(_ s: ReporterSnapshot) -> String {
        s.devices.map { "\($0.id):\($0.level ?? -1):\($0.isCharging.map { $0 ? 1 : 0 } ?? -1):\($0.isLowPowerMode)" }
            .sorted().joined(separator: "|")
    }
}
