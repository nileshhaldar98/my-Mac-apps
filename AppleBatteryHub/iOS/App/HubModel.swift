import SwiftUI
import UIKit
import BatteryHubKit

/// Drives the iOS dashboard: measures this device, syncs, and republishes whenever
/// iOS reports a battery change while the app is open.
@MainActor
final class HubModel: ObservableObject {
    @Published private(set) var devices: [DeviceBattery] = []
    @Published private(set) var lastSync: Date?
    @Published private(set) var syncError: String?
    @Published private(set) var isSyncing = false

    private var observers: [NSObjectProtocol] = []
    private var pollTimer: Timer?

    init() {
        reloadFromStore()
        PhoneBLEPeripheral.shared.onRemoteUpdate = { [weak self] in
            Task { @MainActor in self?.reloadFromStore() }
        }
        PhoneBLEPeripheral.shared.start()
        LiveBatteryActivity.endAll() // remove the Lock Screen panel from the previous build
    }

    /// True while the app is on screen (Live Activities can only be started then).
    var isForeground = false

    func reloadFromStore() {
        devices = BatteryStore.shared.allDevices()
        lastSync = BatteryStore.shared.lastSyncDate
        syncError = BatteryStore.shared.lastSyncError
    }

    func refresh(force: Bool = false) async {
        guard !isSyncing else { return }
        isSyncing = true
        let snapshot = LocalCollector.snapshot()
        let result = await SyncCoordinator.shared.sync(local: snapshot, force: force)
        reloadFromStore()
        syncError = result.error
        isSyncing = false
    }

    /// Battery notifications are only delivered while the app is running.
    func startForegroundMonitoring() {
        stopForegroundMonitoring()
        PreciseBattery.clearChargingFromShortcuts()
        UIDevice.current.isBatteryMonitoringEnabled = true
        let names: [Notification.Name] = [
            UIDevice.batteryLevelDidChangeNotification,
            UIDevice.batteryStateDidChangeNotification,
            .NSProcessInfoPowerStateDidChange,
        ]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                PhoneBLEPeripheral.shared.notifyChange()
                Task { @MainActor in await self?.refresh() }
            })
        }
        // While the dashboard is open, check for new Mac data every minute.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        pollTimer?.tolerance = 10
    }

    func stopForegroundMonitoring() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
