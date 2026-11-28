import UIKit
import BatteryHubKit

/// Reads this iPhone/iPad's battery with the public UIDevice API.
///
/// iOS only lets apps read the battery while the app's process is running
/// (foreground, an App Intent / Shortcuts automation, or a background refresh).
/// There is no continuous background monitoring, so every reading is timestamped.
enum LocalCollector {
    @MainActor
    static func snapshot() -> ReporterSnapshot {
        let device = UIDevice.current
        // In the background iOS can hand back a cached charging state; switching monitoring
        // off and on makes it fetch the current one.
        device.isBatteryMonitoringEnabled = false
        device.isBatteryMonitoringEnabled = true

        let raw = device.batteryLevel // -1.0 when unknown (e.g. Simulator)
        let rounded: Int? = raw < 0 ? nil : Int((raw * 100).rounded())
        // iOS 17+ rounds this to the nearest 5% for apps. If Shortcuts recently gave us the
        // exact percentage and it agrees with the rounded value, show the exact one instead.
        let level = PreciseBattery.refine(rounded)

        var charging: Bool?
        switch device.batteryState {
        case .charging, .full: charging = true
        case .unplugged:       charging = false
        default:               charging = nil
        }
        // A Shortcuts "Charger" automation knows for certain – it fired on the plug/unplug itself.
        if let fromShortcuts = PreciseBattery.chargingFromShortcuts() { charging = fromShortcuts }

        let isPad = device.userInterfaceIdiom == .pad
        let id = LocalIdentity.reporterID
        let name = LocalIdentity.customName ?? (isPad ? "iPad" : "iPhone")

        let battery = DeviceBattery(
            id: id,
            name: name,
            kind: isPad ? .iPad : .iPhone,
            level: level,
            isCharging: charging,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            updatedAt: .now,
            reportedBy: id
        )
        return ReporterSnapshot(reporterID: id, reporterName: name,
                                platform: isPad ? "iPadOS" : "iOS", devices: [battery])
    }
}

/// Exact iPhone battery % supplied by Shortcuts' "Get Battery Level" (which isn't rounded).
enum PreciseBattery {
    private static let levelKey = "preciseBatteryLevel"
    private static let dateKey = "preciseBatteryDate"

    private static let chargingKey = "shortcutsCharging"
    private static let chargingDateKey = "shortcutsChargingDate"

    static func recordCharging(_ charging: Bool) {
        AppGroup.defaults.set(charging, forKey: chargingKey)
        AppGroup.defaults.set(Date.now, forKey: chargingDateKey)
    }

    /// The state from the last Charger automation, kept until the app sees the device itself
    /// in the foreground (where iOS's value is always current).
    static func chargingFromShortcuts() -> Bool? {
        guard let date = AppGroup.defaults.object(forKey: chargingDateKey) as? Date,
              Date.now.timeIntervalSince(date) < 12 * 3600 else { return nil }
        return AppGroup.defaults.object(forKey: chargingKey) as? Bool
    }

    static func clearChargingFromShortcuts() {
        AppGroup.defaults.removeObject(forKey: chargingDateKey)
    }

    static func record(_ level: Int) {
        guard (0...100).contains(level) else { return }
        AppGroup.defaults.set(level, forKey: levelKey)
        AppGroup.defaults.set(Date.now, forKey: dateKey)
    }

    /// Uses the exact value only while it's recent and still consistent with iOS's rounded reading.
    static func refine(_ rounded: Int?) -> Int? {
        guard let rounded,
              let date = AppGroup.defaults.object(forKey: dateKey) as? Date,
              Date.now.timeIntervalSince(date) < 30 * 60,
              let exact = AppGroup.defaults.object(forKey: levelKey) as? Int,
              abs(exact - rounded) <= 2 else { return rounded }
        return exact
    }
}
