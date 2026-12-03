import AppKit
import ServiceManagement
import BatteryHubKit

/// Everything the menu bar app does, designed to stay idle most of the time:
/// - MacBook battery: IOKit notification (no polling).
/// - Accessories: re-scan on Bluetooth connect/disconnect, and every 5 min only while headphones are connected.
/// - Remote devices: watch the iCloud Drive folder for changes, plus a 5-minute safety pull.
@MainActor
final class MacHubModel: ObservableObject {
    @Published private(set) var devices: [DeviceBattery] = []
    @Published private(set) var lastSync: Date?
    @Published private(set) var syncError: String?
    @Published private(set) var isSyncing = false
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    @Published private(set) var bluetoothStatus: MacBLECentral.Status = .off

    private let bluetooth = MacBLECentral()
    private var lastBluetoothFingerprint: String?
    private var lastBluetoothSend = Date.distantPast
    private var lastPhoneWidgetReload = Date.distantPast

    private var powerObserver: PowerSourceObserver?
    private var bluetoothMonitor: BluetoothMonitor?
    private var folderWatcher: FolderWatcher?
    private var pullTimer: Timer?
    private var accessoryTimer: Timer?
    private var liveTimer: Timer?
    private var lastDiagnostics: String?
    private var accessories: [DeviceBattery] = []
    private var hidAccessories: [DeviceBattery] = []
    private var pairedAudio: [PairedAudio] = []
    private let nearby = NearbyAirPodsScanner.shared
    private var lastPower: MacPowerReading?
    private var pendingSync: Task<Void, Never>?
    private var pendingScan: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?

    init() {
        reloadFromStore()
        start()
    }

    /// Phone first in the menu bar, like the iPhone shows the Mac first.
    var menuBarDevice: DeviceBattery? {
        devices.first { $0.kind == .iPhone } ?? devices.first
    }

    func reloadFromStore() {
        devices = BatteryStore.shared.allDevices()
        lastSync = BatteryStore.shared.lastSyncDate
        syncError = BatteryStore.shared.lastSyncError
    }

    private func start() {
        lastPower = MacPowerSource.read()

        bluetooth.onStatusChange = { [weak self] status in
            Task { @MainActor in self?.bluetoothStatus = status }
        }
        bluetooth.onPhoneSnapshot = { [weak self] snapshot in
            Task { @MainActor in self?.receivePhoneSnapshot(snapshot) }
        }
        bluetooth.onPhoneExactLevel = { [weak self] level in
            Task { @MainActor in self?.receivePhoneExactLevel(level) }
        }

        powerObserver = PowerSourceObserver { [weak self] in
            Task { @MainActor in self?.powerChanged() }
        }
        nearby.onChange = { [weak self] in
            Task { @MainActor in
                self?.rebuildAccessories()
                self?.scheduleSync(after: 1)
            }
        }
        nearby.start()

        bluetoothMonitor = BluetoothMonitor { [weak self] in
            // Battery levels show up a few seconds after a connection.
            Task { @MainActor in self?.scheduleAccessoryScan(after: 6) }
        }
        restartFolderWatcher()

        pullTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.sync() }
        }
        pullTimer?.tolerance = 60

        accessoryTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in
                if BluetoothBatteries.hasConnectedAudioDevice() != false { self?.scheduleAccessoryScan(after: 0) }
            }
        }
        accessoryTimer?.tolerance = 60

        // Live AirPods: re-check the per-part power data every 5 s (a few ms of work).
        liveTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.pairedAudio.isEmpty else { return }
                if self.refreshAccessoriesFromPower() { await self.sync() }
            }
        }
        liveTimer?.tolerance = 1

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.scheduleAccessoryScan(after: 10)
                await self?.sync(force: true)
            }
        }

        Task {
            await scanAccessories()
            await sync(force: true)
        }
    }

    // MARK: Events

    private func powerChanged() {
        let now = MacPowerSource.read()
        defer { lastPower = now }
        // macOS also fires this when an AirPods part changes (bud into the case, charging…).
        let accessoriesChanged = refreshAccessoriesFromPower()
        let chargingChanged = now.isCharging != lastPower?.isCharging || now.isOnAC != lastPower?.isOnAC
        if chargingChanged || accessoriesChanged {
            pendingSync?.cancel()
            pendingSync = nil
            Task { await sync() }
        } else if now.level != lastPower?.level {
            // Coalesce rapid level ticks into one upload.
            scheduleSync(after: 1)
        }
    }

    private func scheduleSync(after seconds: Double) {
        guard pendingSync == nil else { return }
        pendingSync = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.sync()
            self?.pendingSync = nil
        }
    }

    func scheduleAccessoryScan(after seconds: Double) {
        pendingScan?.cancel()
        pendingScan = Task { [weak self] in
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled else { return }
            await self?.scanAccessories()
            await self?.sync()
        }
    }

    private func scanAccessories() async {
        let paired = await BluetoothBatteries.scanPaired(reporterID: LocalIdentity.reporterID)
        hidAccessories = paired.hid
        pairedAudio = paired.audio
        nearby.pairedProductIDs = Set(paired.audio.filter { $0.kind == .airPods }.compactMap(\.productID))
        rebuildAccessories()
    }

    /// Re-reads AirPods parts (fast) and reports whether anything visible changed.
    @discardableResult
    private func refreshAccessoriesFromPower() -> Bool {
        let before = devicesFingerprint(accessories)
        rebuildAccessories()
        return before != devicesFingerprint(accessories)
    }

    private func devicesFingerprint(_ devices: [DeviceBattery]) -> String {
        devices.map { "\($0.id):\($0.level ?? -1):\($0.isCharging.map { $0 ? 1 : 0 } ?? -1)" }.joined(separator: "|")
    }

    /// Combines the last System Information scan with live nearby AirPods broadcasts.
    private func rebuildAccessories() {
        accessories = hidAccessories + BluetoothBatteries.makeAudioDevices(
            pairedAudio, nearby: nearby.current(), reporterID: LocalIdentity.reporterID)
    }

    // MARK: Sync

    func sync(force: Bool = false) async {
        guard !isSyncing else { return }
        isSyncing = true
        let snapshot = LocalCollector.snapshot(accessories: accessories)
        sendToPhoneIfNeeded(withExactPhoneLevel(snapshot), force: force)
        let result = await SyncCoordinator.shared.sync(local: snapshot, force: force)
        reloadFromStore()
        syncError = result.error
        isSyncing = false
        writeDiagnostics()
        if folderWatcher == nil { restartFolderWatcher() }
    }

    /// Called when the menu opens: fresh accessories + pull.
    func refreshNow() {
        bluetooth.readPhoneNow()
        scheduleAccessoryScan(after: 0)
    }

    func restartFolderWatcher() {
        folderWatcher = nil
        guard SyncMode.current == .iCloudDrive else { return }
        let url = SharedFolder.macDefaultURL
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        folderWatcher = FolderWatcher(url: url) { [weak self] in
            Task { @MainActor in self?.scheduleSync(after: 1) }
        }
    }

    // MARK: Bluetooth (real-time link to the iPhone)

    /// iOS gives apps the battery rounded to 5%; the Bluetooth Battery Service gives the exact value.
    private var phoneExact: (level: Int, at: Date)?
    private var lastPhoneReporterID: String?

    private func receivePhoneExactLevel(_ level: Int) {
        phoneExact = (level, .now)
        guard let id = lastPhoneReporterID, let snapshot = BatteryStore.shared.snapshot(for: id) else { return }
        receivePhoneSnapshot(snapshot, refreshTime: true)
        // Share it with the iPhone too, so its own widget shows the exact number.
        Task { await sync(force: true) }
    }

    private func applyExact(_ snapshot: ReporterSnapshot, refreshTime: Bool) -> ReporterSnapshot {
        guard let exact = phoneExact, Date.now.timeIntervalSince(exact.at) < 120 else { return snapshot }
        var s = snapshot
        s.devices = s.devices.map { d in
            guard d.kind == .iPhone || d.kind == .iPad, d.id == s.reporterID,
                  let rounded = d.level, abs(rounded - exact.level) <= 3 else { return d }
            var d = d
            d.level = exact.level
            if refreshTime { d.updatedAt = exact.at }
            return d
        }
        if refreshTime { s.publishedAt = exact.at }
        return s
    }

    private func receivePhoneSnapshot(_ incoming: ReporterSnapshot, refreshTime: Bool = false) {
        lastPhoneReporterID = incoming.reporterID
        let snapshot = applyExact(incoming, refreshTime: refreshTime)
        let before = BatteryStore.shared.snapshot(for: snapshot.reporterID)
        guard BatteryStore.shared.save(snapshot) else { return }
        reloadFromStore()
        let valuesChanged = fingerprint(before) != fingerprint(snapshot)
        if valuesChanged || Date.now.timeIntervalSince(lastPhoneWidgetReload) > 300 {
            lastPhoneWidgetReload = .now
            Task { await SyncCoordinator.shared.reloadWidgetsIfChanged() }
        }
        writeDiagnostics()
    }

    /// Adds the iPhone's exact % (from the Battery Service) to what we send it.
    private func withExactPhoneLevel(_ snapshot: ReporterSnapshot) -> ReporterSnapshot {
        guard let id = lastPhoneReporterID, let exact = phoneExact,
              Date.now.timeIntervalSince(exact.at) < 120 else { return snapshot }
        var s = snapshot
        s.devices.append(DeviceBattery(id: id, name: "iPhone", kind: .iPhone, level: exact.level,
                                       isCharging: nil, updatedAt: exact.at, reportedBy: s.reporterID,
                                       detail: "exact"))
        return s
    }

    private func sendToPhoneIfNeeded(_ snapshot: ReporterSnapshot, force: Bool) {
        let fp = fingerprint(snapshot)
        guard force || fp != lastBluetoothFingerprint || Date.now.timeIntervalSince(lastBluetoothSend) > 600 else { return }
        lastBluetoothFingerprint = fp
        lastBluetoothSend = .now
        bluetooth.send(snapshot)
    }

    private func fingerprint(_ snapshot: ReporterSnapshot?) -> String {
        guard let snapshot else { return "" }
        return snapshot.devices.map { "\($0.id):\($0.level ?? -1):\($0.isCharging == true):\($0.isLowPowerMode)" }
            .sorted().joined(separator: "|")
    }

    /// Small status file next to the sync data (iCloud Drive › Battery Hub › _mac-status.txt)
    /// so problems can be diagnosed without opening anything.
    func writeDiagnostics() {
        let f = ISO8601DateFormatter()
        var lines = ["bluetooth: \(bluetoothStatus) battery-service: \(bluetooth.batteryServiceInfo)"]
        for d in devices {
            lines.append("\(d.kind.rawValue) \(d.levelText) charging=\(d.isCharging.map(String.init) ?? "?") at \(f.string(from: d.updatedAt)) \(d.detail ?? "")")
        }
        // Raw sources, so charging states can be checked against what macOS itself reports.
        lines.append("--- pmset accps ---")
        lines += AccessoryPower.read().map { "\($0.name) id=\($0.id) \($0.level)% state='\($0.state)'" }
        if !nearby.lastRawHex.isEmpty {
            lines.append("--- nearby broadcast ---")
            lines.append(nearby.lastRawHex)
        }
        let body = lines.joined(separator: "\n")
        // Only write when something changed – this folder is watched, so rewriting would loop.
        guard body != lastDiagnostics else { return }
        lastDiagnostics = body
        // Developer diagnostics: written next to the project if it exists on this Mac.
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = ["Developer/my-Mac-apps/AppleBatteryHub/build-logs", "Developer/AppleBatteryHub/build-logs"]
            .map { home.appendingPathComponent($0, isDirectory: true) }
        guard let dir = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else { return }
        let url = dir.appendingPathComponent("live-status.txt")
        try? ("written: \(f.string(from: .now))\n" + body).write(to: url, atomically: true, encoding: .utf8)
    }

    var bluetoothStatusText: String {
        switch bluetoothStatus {
        case .live:       return "iPhone connected via Bluetooth: live updates"
        case .connecting: return "Connecting to iPhone over Bluetooth…"
        case .searching:  return "Looking for iPhone over Bluetooth…"
        case .off:        return "Bluetooth is off"
        }
    }

    // MARK: Settings

    func setSyncMode(_ mode: SyncMode) {
        SyncMode.current = mode
        restartFolderWatcher()
        Task { await sync(force: true) }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            syncError = "Launch at login: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openSyncFolder() {
        NSWorkspace.shared.open(SharedFolder.macDefaultURL)
    }
}
