import AppIntents
import SwiftUI
import BatteryHubKit

// Compiled into BOTH apps. `LocalCollector` is the platform-specific reader in each app target:
// iOS reads UIDevice; macOS reads IOKit power sources + Bluetooth accessories.

// MARK: - Update iPhone Battery

struct UpdateIPhoneBatteryIntent: AppIntent {
    static var title: LocalizedStringResource = "Update iPhone Battery"
    static var description = IntentDescription(
        "On iPhone: measures the battery now and syncs it to your Mac. On Mac: fetches the latest iPhone reading. Returns the percentage, or -1 if unavailable.",
        categoryName: "Battery"
    )
    static var openAppWhenRun = false

    @Parameter(title: "Exact Battery Level",
               description: "Optional. Pass Shortcuts' “Get Battery Level” here: iOS only gives apps the battery rounded to 5%, but Shortcuts gets the exact percentage.")
    var exactLevel: Int?

    @Parameter(title: "Is Charging",
               description: "Optional. In a Charger automation set this to On for “Is Connected” and Off for “Is Disconnected”, so the charging state is exact even in the background.")
    var isCharging: Bool?

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        #if os(iOS)
        if let exactLevel { PreciseBattery.record(exactLevel) }
        if let isCharging { PreciseBattery.recordCharging(isCharging) }
        let snapshot = await LocalCollector.snapshot()
        await MainActor.run {
            PhoneBLEPeripheral.shared.start()
            PhoneBLEPeripheral.shared.notifyChange()
        }
        let result = await SyncCoordinator.shared.sync(local: snapshot, force: true)
        let device = snapshot.devices.first
        #else
        let result = await SyncCoordinator.shared.sync(local: nil)
        let device = BatteryStore.shared.allDevices().first { $0.kind == .iPhone }
        #endif
        return IntentHelpers.result(for: device, label: "iPhone", syncError: result.error)
    }
}

// MARK: - Update MacBook Battery

struct UpdateMacBookBatteryIntent: AppIntent {
    static var title: LocalizedStringResource = "Update MacBook Battery"
    static var description = IntentDescription(
        "On Mac: measures the MacBook battery now and syncs it. On iPhone: fetches the latest MacBook reading. Returns the percentage, or -1 if unavailable.",
        categoryName: "Battery"
    )
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        #if os(macOS)
        let snapshot = await LocalCollector.snapshot()
        let result = await SyncCoordinator.shared.sync(local: snapshot, force: true)
        let device = snapshot.devices.first { $0.kind == .mac }
        #else
        let result = await SyncCoordinator.shared.sync(local: await LocalCollector.snapshot())
        let device = BatteryStore.shared.allDevices().first { $0.kind == .mac }
        #endif
        return IntentHelpers.result(for: device, label: "MacBook", syncError: result.error)
    }
}

// MARK: - Refresh All Devices

struct RefreshAllDevicesIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh All Devices"
    static var description = IntentDescription(
        "Measures this device, uploads it, downloads the other devices' latest readings and refreshes the widgets.",
        categoryName: "Battery"
    )
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        #if os(iOS)
        await MainActor.run { PhoneBLEPeripheral.shared.start(); PhoneBLEPeripheral.shared.notifyChange() }
        #endif
        let snapshot = await LocalCollector.snapshot()
        let result = await SyncCoordinator.shared.sync(local: snapshot, force: true)
        let count = BatteryStore.shared.allDevices().count
        if let error = result.error {
            return .result(value: count, dialog: "Updated this device, but sync failed: \(error)")
        }
        return .result(value: count, dialog: "Refreshed \(count) devices.")
    }
}

// MARK: - Show All Device Batteries

struct ShowAllDeviceBatteriesIntent: AppIntent {
    static var title: LocalizedStringResource = "Show All Device Batteries"
    static var description = IntentDescription(
        "Shows every device's battery level with the time it was last updated.",
        categoryName: "Battery"
    )
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        #if os(iOS)
        await MainActor.run { PhoneBLEPeripheral.shared.start(); PhoneBLEPeripheral.shared.notifyChange() }
        #endif
        let snapshot = await LocalCollector.snapshot()
        await SyncCoordinator.shared.sync(local: snapshot)
        let devices = BatteryStore.shared.allDevices()
        let now = Date.now
        let summary = devices.isEmpty
            ? "No devices have reported yet."
            : devices.map { d in
                d.isAvailable ? "\(d.name) \(d.levelText) (\(d.shortAge(at: now)))" : "\(d.name) unavailable"
            }.joined(separator: ", ")
        return .result(value: summary, dialog: "\(summary)", view: BatteriesSnippetView(devices: devices, now: now))
    }
}

struct BatteriesSnippetView: View {
    let devices: [DeviceBattery]
    let now: Date

    var body: some View {
        VStack(spacing: 8) {
            ForEach(devices.prefix(8)) { d in
                DeviceRow(device: d, now: now, compact: true)
            }
        }
        .padding()
    }
}

// MARK: - Helpers

enum IntentHelpers {
    static func result(for device: DeviceBattery?, label: String, syncError: String?)
        -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        guard let device, let level = device.level else {
            let reason = syncError.map { " (\($0))" } ?? ""
            return .result(value: -1, dialog: "\(label) battery is unavailable right now\(reason).")
        }
        var text = "\(device.name) is at \(level)%"
        if device.isCharging == true { text += " and charging" }
        text += ". \(device.longAge())."
        return .result(value: level, dialog: "\(text)")
    }
}

// MARK: - App Shortcuts (Siri / Spotlight / Shortcuts app)

struct BatteryHubShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShowAllDeviceBatteriesIntent(),
                    phrases: ["Show my batteries in \(.applicationName)",
                              "Show all device batteries in \(.applicationName)"],
                    shortTitle: "Show All Batteries",
                    systemImageName: "battery.75percent")
        AppShortcut(intent: RefreshAllDevicesIntent(),
                    phrases: ["Refresh all devices in \(.applicationName)"],
                    shortTitle: "Refresh All Devices",
                    systemImageName: "arrow.triangle.2.circlepath")
        AppShortcut(intent: UpdateIPhoneBatteryIntent(),
                    phrases: ["Update iPhone battery in \(.applicationName)"],
                    shortTitle: "Update iPhone Battery",
                    systemImageName: "iphone")
        AppShortcut(intent: UpdateMacBookBatteryIntent(),
                    phrases: ["Update MacBook battery in \(.applicationName)"],
                    shortTitle: "Update MacBook Battery",
                    systemImageName: "laptopcomputer")
    }
}
