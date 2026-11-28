import CoreBluetooth
import BatteryHubKit

/// What a nearby AirPods case broadcasts (the same Bluetooth advertisement that drives
/// Apple's battery pop-up). Levels come in 10% steps; charging flags per bud and case.
struct NearbyAirPods: Equatable {
    var productID: UInt16
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var leftCharging: Bool
    var rightCharging: Bool
    var caseCharging: Bool
    var rssi: Int
    var seenAt: Date

    /// Values only (ignores signal strength / time) – used to detect real changes.
    var signature: String {
        "\(left ?? -1)|\(right ?? -1)|\(caseLevel ?? -1)|\(leftCharging)|\(rightCharging)|\(caseCharging)"
    }

    /// Parses Apple manufacturer data (company 0x004C, "proximity pairing" type 0x07).
    /// Layout: 4C 00 | 07 | len | 01 | model(2, LE) | status | L/R nibbles | charge flags + case nibble | …
    static func parse(_ data: Data, rssi: Int) -> NearbyAirPods? {
        let b = [UInt8](data)
        guard b.count >= 11, b[0] == 0x4C, b[1] == 0x00, b[2] == 0x07, b[4] == 0x01 else { return nil }
        let productID = UInt16(b[5]) | (UInt16(b[6]) << 8)
        let flipped = ((b[7] >> 4) & 0x02) == 0
        let hi = Int(b[8] >> 4), lo = Int(b[8] & 0x0F)
        let flags = b[9] >> 4
        func pct(_ v: Int) -> Int? { v <= 10 ? v * 10 : nil } // 15 = unknown / not in range
        return NearbyAirPods(
            productID: productID,
            left: pct(flipped ? hi : lo),
            right: pct(flipped ? lo : hi),
            caseLevel: pct(Int(b[9] & 0x0F)),
            leftCharging: flags & (flipped ? 0b0010 : 0b0001) != 0,
            rightCharging: flags & (flipped ? 0b0001 : 0b0010) != 0,
            caseCharging: flags & 0b0100 != 0,
            rssi: rssi,
            seenAt: .now)
    }
}

/// Listens for nearby AirPods advertisements with public CoreBluetooth scanning.
/// Scans in short bursts (6 s every 30 s) to keep power use low.
/// Only accepts models that are paired with this Mac and close by (strong signal),
/// so someone else's AirPods across the room are ignored.
final class NearbyAirPodsScanner: NSObject, CBCentralManagerDelegate {
    static let shared = NearbyAirPodsScanner()

    /// Product IDs of AirPods paired with this Mac (from System Information).
    var pairedProductIDs: Set<UInt16> = []
    var onChange: (() -> Void)?

    /// Minimum signal strength (dBm) – roughly within 1–2 metres.
    var minimumRSSI = -70
    /// Readings older than this are ignored (the case stops broadcasting when closed).
    var freshness: TimeInterval = 120

    private var central: CBCentralManager?
    private var burstTimer: Timer?
    private var readings: [UInt16: NearbyAirPods] = [:]
    /// Raw bytes of the last accepted broadcast (for diagnostics).
    private(set) var lastRawHex: String = ""
    private var isScanning = false
    /// While your case is open we keep listening, so the moment you drop the buds in
    /// (charging) and close the lid is captured.
    private var activeUntil = Date.distantPast

    func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main)
    }

    /// Fresh readings keyed by product ID.
    func current(now: Date = .now) -> [UInt16: NearbyAirPods] {
        readings.filter { now.timeIntervalSince($0.value.seenAt) < freshness }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            burstTimer?.invalidate()
            return
        }
        scanBurst()
        burstTimer?.invalidate()
        burstTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.scanBurst() }
        burstTimer?.tolerance = 5
    }

    private func scanBurst() {
        guard let central, central.state == .poweredOn, !pairedProductIDs.isEmpty, !isScanning else { return }
        isScanning = true
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        scheduleStop()
    }

    private func scheduleStop() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self else { return }
            if Date.now < self.activeUntil {
                self.scheduleStop()
            } else {
                self.central?.stopScan()
                self.isScanning = false
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let rssi = RSSI.intValue
        guard rssi >= minimumRSSI, rssi < 0,
              let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
              let reading = NearbyAirPods.parse(data, rssi: rssi),
              pairedProductIDs.contains(reading.productID) else { return }

        let previous = readings[reading.productID]
        // If two cases of the same model are around, prefer the closer one.
        if let previous, Date.now.timeIntervalSince(previous.seenAt) < 10, previous.rssi > rssi + 6 { return }
        readings[reading.productID] = reading
        lastRawHex = data.prefix(12).map { String(format: "%02x", $0) }.joined()
        activeUntil = Date.now.addingTimeInterval(20)
        if previous == nil || previous?.signature != reading.signature
            || Date.now.timeIntervalSince(previous!.seenAt) > freshness {
            onChange?()
        }
    }
}
