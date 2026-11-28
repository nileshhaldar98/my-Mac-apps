import Foundation
import IOKit
import IOBluetooth
import BatteryHubKit

/// A pair of headphones paired with this Mac, as reported by System Information.
struct PairedAudio {
    var id: String
    var name: String
    var kind: DeviceKind
    var productID: UInt16?
    var connected: Bool
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var main: Int?
}

/// Bluetooth accessory batteries on the Mac, from public sources only:
/// 1. IOKit `BatteryPercent` for Magic Keyboard / Mouse / Trackpad.
/// 2. `system_profiler SPBluetoothDataType -json` for exact AirPods levels while connected to this Mac.
/// 3. Nearby AirPods advertisements (`NearbyAirPodsScanner`) for charging state and for levels when
///    the case is open nearby but the AirPods aren't connected to the Mac.
/// Like Apple's Batteries widget, AirPods appear as separate Left, Right and Case entries.
/// Last reading of a pair of AirPods, kept so they stay visible after the case is closed –
/// exactly like Apple's Batteries widget, which keeps showing the buds charging in the case.
struct AirPodsMemory: Codable {
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var leftCharging: Bool?
    var rightCharging: Bool?
    var caseCharging: Bool?
    var seenAt: Date
}

enum BluetoothBatteries {
    private static let knownAudioKey = "knownAudioAccessoryIDs"
    private static let memoryKey = "airPodsMemory"

    /// How long a closed case keeps showing its last reading (shown with its age once older than 30 min).
    static let memoryLifetime: TimeInterval = 12 * 3600

    private static func loadMemory() -> [String: AirPodsMemory] {
        guard let data = AppGroup.defaults.data(forKey: memoryKey),
              let m = try? JSONDecoder().decode([String: AirPodsMemory].self, from: data) else { return [:] }
        return m
    }

    private static func saveMemory(_ m: [String: AirPodsMemory]) {
        if let data = try? JSONEncoder().encode(m) { AppGroup.defaults.set(data, forKey: memoryKey) }
    }

    /// Full scan used by App Intents.
    static func scan(reporterID: String) async -> [DeviceBattery] {
        let paired = await scanPaired(reporterID: reporterID)
        return paired.hid + makeAudioDevices(paired.audio, nearby: NearbyAirPodsScanner.shared.current(),
                                             reporterID: reporterID)
    }

    static func scanPaired(reporterID: String) async -> (hid: [DeviceBattery], audio: [PairedAudio]) {
        let hid = hidDevices(reporterID: reporterID)
        guard let data = await runSystemProfiler() else { return (hid, []) }
        let hidIDs = Set(hid.map(\.id))
        let audio = parseSystemProfiler(data).filter { !hidIDs.contains($0.id) }
        return (hid, audio)
    }

    /// `true` / `false` when Bluetooth access is granted; `nil` when we can't tell.
    static func hasConnectedAudioDevice() -> Bool? {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice], !paired.isEmpty else {
            return nil
        }
        return paired.contains { $0.isConnected() && $0.deviceClassMajor == 0x04 }
    }

    // MARK: Building entries

    static func makeAudioDevices(_ audio: [PairedAudio], nearby: [UInt16: NearbyAirPods],
                                 power: [AccessoryPowerPart] = AccessoryPower.read(),
                                 reporterID: String) -> [DeviceBattery] {
        var known = Set(AppGroup.defaults.stringArray(forKey: knownAudioKey) ?? [])
        var memory = loadMemory()
        var result: [DeviceBattery] = []

        for a in audio {
            let near = a.productID.flatMap { nearby[$0] }

            if a.kind == .airPods {
                // Exact levels while connected to this Mac; otherwise the nearby broadcast (10% steps).
                // 1) macOS power manager: exact %, per-part charging, updates instantly.
                let base = AccessoryPower.normalized(a.name)
                let parts = power.filter {
                    let n = AccessoryPower.normalized($0.name)
                    return n == base || n == base + "case"
                }
                let casePart = parts.first { $0.isCase }
                // macOS numbers the parts case, left, right (case+1 = left, case+2 = right).
                var buds = parts.filter { !$0.isCase }.sorted { a, b in
                    guard let c = casePart?.id else { return a.id < b.id }
                    func rank(_ id: Int) -> Int { id > c ? id - c : id - c + 1000 }
                    return rank(a.id) < rank(b.id)
                }
                // Orient the buds with System Information's Left/Right values when they differ.
                if buds.count == 2, let l = a.left, let r = a.right, l != r,
                   buds[0].level == r, buds[1].level == l {
                    buds.swapAt(0, 1)
                }
                var leftPart = buds.first
                var rightPart = buds.count > 1 ? buds[1] : nil
                if buds.count == 1, let only = buds.first, let r = a.right, only.level == r, a.left != r {
                    leftPart = nil
                    rightPart = only
                }

                // 2) System Information while connected, 3) the nearby broadcast otherwise.
                let liveLeft = leftPart?.level ?? (a.connected ? (a.left ?? near?.left) : near?.left)
                let liveRight = rightPart?.level ?? (a.connected ? (a.right ?? near?.right) : near?.right)
                let liveCase = casePart?.level ?? (a.connected ? (a.caseLevel ?? near?.caseLevel) : near?.caseLevel)
                var source = (a.connected || !parts.isEmpty) ? nil : (near != nil ? "Nearby" : nil)
                var updatedAt = Date.now
                var leftCharging = leftPart?.isCharging ?? near?.leftCharging
                var rightCharging = rightPart?.isCharging ?? near?.rightCharging
                var caseCharging = casePart?.isCharging ?? near?.caseCharging
                var (left2, right2, case2) = (liveLeft, liveRight, liveCase)

                if liveLeft == nil && liveRight == nil && liveCase == nil,
                   let last = memory[a.id], Date.now.timeIntervalSince(last.seenAt) < memoryLifetime {
                    // Case closed / out of range: keep the last reading with its real timestamp.
                    (left2, right2, case2) = (last.left, last.right, last.caseLevel)
                    // Buds in a closed case keep charging from it, so their last state stands.
                    leftCharging = last.leftCharging
                    rightCharging = last.rightCharging
                    // Whether the closed case is plugged in can't be known – don't guess.
                    caseCharging = nil
                    updatedAt = last.seenAt
                    source = (last.leftCharging == true || last.rightCharging == true) ? "In case" : "Last seen"
                } else if liveLeft != nil || liveRight != nil || liveCase != nil {
                    let previous = memory[a.id]
                    var m = previous ?? AirPodsMemory(seenAt: .now)
                    // When the lid closes and only one bud stays connected, a missing bud is in the case.
                    if leftPart == nil, rightPart != nil, casePart != nil, leftCharging == nil { leftCharging = true }
                    if rightPart == nil, leftPart != nil, casePart != nil, rightCharging == nil { rightCharging = true }
                    // Keep the last known charging state when this update doesn't include one.
                    leftCharging = leftCharging ?? previous?.leftCharging
                    rightCharging = rightCharging ?? previous?.rightCharging
                    if let liveLeft { m.left = liveLeft; m.leftCharging = leftCharging }
                    if let liveRight { m.right = liveRight; m.rightCharging = rightCharging }
                    if let liveCase { m.caseLevel = liveCase; m.caseCharging = caseCharging }
                    m.seenAt = .now
                    memory[a.id] = m
                    // A part that just dropped off (bud left in the closed case, out of range…)
                    // keeps its last reading, like Apple's widget, instead of disappearing.
                    if liveLeft == nil, let l = previous?.left { left2 = l; leftCharging = leftCharging ?? previous?.leftCharging }
                    if liveRight == nil, let r = previous?.right { right2 = r; rightCharging = rightCharging ?? previous?.rightCharging }
                    if liveCase == nil, let c = previous?.caseLevel { case2 = c; caseCharging = nil }
                }
                let left = left2, right = right2, caseLevel = case2

                if left == nil && right == nil && caseLevel == nil {
                    guard a.connected || known.contains(a.id) else { continue }
                    result.append(DeviceBattery(id: a.id, name: a.name, kind: .airPods, level: nil, isCharging: nil,
                                                reportedBy: reporterID,
                                                detail: a.connected ? "Connected – level not reported"
                                                                    : "Not nearby – open the case near your Mac"))
                    continue
                }
                known.insert(a.id)
                func budDetail(_ charging: Bool?) -> String? {
                    if let source { return source }
                    guard let charging else { return nil }
                    return charging ? "In case" : "In use"
                }
                if let left {
                    result.append(DeviceBattery(id: "\(a.id)-L", name: "\(a.name) Left", kind: .airPodLeft,
                                                level: left, isCharging: leftCharging, updatedAt: updatedAt,
                                                reportedBy: reporterID, detail: budDetail(leftCharging)))
                }
                if let right {
                    result.append(DeviceBattery(id: "\(a.id)-R", name: "\(a.name) Right", kind: .airPodRight,
                                                level: right, isCharging: rightCharging, updatedAt: updatedAt,
                                                reportedBy: reporterID, detail: budDetail(rightCharging)))
                }
                if let caseLevel {
                    result.append(DeviceBattery(id: "\(a.id)-case", name: "\(a.name) Case", kind: .airPodsCase,
                                                level: caseLevel, isCharging: caseCharging, updatedAt: updatedAt,
                                                reportedBy: reporterID, detail: source == "In case" ? "Last seen" : source))
                }
            } else {
                // Other headphones (Beats etc.): one entry, only while connected.
                guard a.connected else {
                    if known.contains(a.id) {
                        result.append(DeviceBattery(id: a.id, name: a.name, kind: a.kind, level: nil, isCharging: nil,
                                                    reportedBy: reporterID, detail: "Not connected to Mac"))
                    }
                    continue
                }
                let level = a.main ?? [a.left, a.right].compactMap { $0 }.min()
                if level != nil { known.insert(a.id) }
                result.append(DeviceBattery(id: a.id, name: a.name, kind: a.kind, level: level, isCharging: nil,
                                            reportedBy: reporterID))
            }
        }
        AppGroup.defaults.set(Array(known), forKey: knownAudioKey)
        saveMemory(memory)
        return result
    }

    // MARK: HID accessories (IOKit)

    static func hidDevices(reporterID: String) -> [DeviceBattery] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           IOServiceMatching("AppleDeviceManagementHIDEventService"),
                                           &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var devices: [DeviceBattery] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            if let percent = property("BatteryPercent") as? Int {
                let name = property("Product") as? String ?? "Accessory"
                let address = (property("DeviceAddress") as? String).map(normalize) ?? name
                devices.append(DeviceBattery(id: "bt-\(address)", name: name,
                                             kind: kind(forName: name, minorType: nil),
                                             level: percent, isCharging: nil, reportedBy: reporterID))
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return devices
    }

    // MARK: system_profiler

    static func runSystemProfiler() async -> Data? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
                process.arguments = ["SPBluetoothDataType", "-json"]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                do { try process.run() } catch {
                    continuation.resume(returning: nil)
                    return
                }
                let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: timeout)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                timeout.cancel()
                continuation.resume(returning: process.terminationStatus == 0 ? data : nil)
            }
        }
    }

    static func parseSystemProfiler(_ data: Data) -> [PairedAudio] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let blocks = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        var result: [PairedAudio] = []
        for block in blocks {
            for (listKey, connected) in [("device_connected", true), ("device_not_connected", false)] {
                guard let entries = block[listKey] as? [[String: Any]] else { continue }
                for entry in entries {
                    for (name, value) in entry {
                        guard let props = value as? [String: Any] else { continue }
                        let deviceKind = kind(forName: name, minorType: props["device_minorType"] as? String)
                        guard deviceKind == .airPods || deviceKind == .headphones else { continue }
                        let address = (props["device_address"] as? String).map(normalize) ?? name
                        result.append(PairedAudio(
                            id: "bt-\(address)", name: name, kind: deviceKind,
                            productID: hex(props["device_productID"]),
                            connected: connected,
                            left: percent(props["device_batteryLevelLeft"]),
                            right: percent(props["device_batteryLevelRight"]),
                            caseLevel: percent(props["device_batteryLevelCase"]),
                            main: percent(props["device_batteryLevelMain"]) ?? percent(props["device_battery_level_main"])))
                    }
                }
            }
        }
        return result
    }

    // MARK: Helpers

    static func kind(forName name: String, minorType: String?) -> DeviceKind {
        let n = name.lowercased()
        if n.contains("airpods") { return .airPods }
        if n.contains("keyboard") || minorType == "Keyboard" { return .keyboard }
        if n.contains("trackpad") || minorType == "Trackpad" { return .trackpad }
        if n.contains("mouse") || minorType == "Mouse" { return .mouse }
        if n.contains("beats") || minorType == "Headphones" || minorType == "Headset" { return .headphones }
        return .other
    }

    private static func percent(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        guard let s = value as? String else { return nil }
        return Int(s.filter(\.isNumber))
    }

    /// "0x2014" → 0x2014
    private static func hex(_ value: Any?) -> UInt16? {
        if let i = value as? Int { return UInt16(truncatingIfNeeded: i) }
        guard var s = value as? String else { return nil }
        s = s.lowercased().replacingOccurrences(of: "0x", with: "")
        return UInt16(s, radix: 16)
    }

    private static func normalize(_ address: String) -> String {
        address.uppercased().replacingOccurrences(of: "-", with: ":")
    }
}

/// Re-scans accessories when any Bluetooth device connects or disconnects.
final class BluetoothMonitor: NSObject {
    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [IOBluetoothUserNotification] = []
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        super.init()
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self,
                                                         selector: #selector(deviceConnected(_:device:)))
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if let n = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:))) {
            disconnectNotifications.append(n)
        }
        onChange()
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        notification.unregister()
        disconnectNotifications.removeAll { $0 === notification }
        onChange()
    }

    deinit {
        connectNotification?.unregister()
        disconnectNotifications.forEach { $0.unregister() }
    }
}
