import Foundation
import BatteryHubKit

/// Builds this Mac's snapshot: its own battery plus Bluetooth accessories it can see.
enum LocalCollector {
    /// Full scan (used by App Intents). Takes ~1–2 s when headphones are connected.
    static func snapshot() async -> ReporterSnapshot {
        let accessories = await BluetoothBatteries.scan(reporterID: LocalIdentity.reporterID)
        return snapshot(accessories: accessories)
    }

    /// Fast path: MacBook battery now + the last accessory scan.
    static func snapshot(accessories: [DeviceBattery]) -> ReporterSnapshot {
        let id = LocalIdentity.reporterID
        let name = LocalIdentity.customName ?? defaultName
        let power = MacPowerSource.read()
        var devices: [DeviceBattery] = []

        if power.hasBattery {
            var detail: String? = nil
            if power.isOnAC && !power.isCharging && !power.isCharged { detail = "On power adapter, not charging" }
            devices.append(DeviceBattery(
                id: id,
                name: name,
                kind: .mac,
                level: power.level,
                isCharging: power.isCharging || (power.isOnAC && power.isCharged),
                isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                updatedAt: .now,
                reportedBy: id,
                detail: detail))
        }
        devices += accessories
        return ReporterSnapshot(reporterID: id, reporterName: name, platform: "macOS", devices: devices)
    }

    /// "MacBook Air" from the hardware model, falling back to the computer name.
    static var defaultName: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        if size > 0 {
            var buffer = [CChar](repeating: 0, count: size)
            sysctlbyname("hw.model", &buffer, &size, nil, 0)
            let model = String(cString: buffer)
            if model.hasPrefix("MacBookAir") { return "MacBook Air" }
            if model.hasPrefix("MacBookPro") { return "MacBook Pro" }
        }
        return Host.current().localizedName ?? "Mac"
    }
}
