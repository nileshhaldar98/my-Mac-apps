import CoreBluetooth
import BatteryHubKit

/// The Mac side of the Bluetooth link: finds the iPhone running Battery Hub, reads its
/// battery every minute (iOS wakes the app to answer) and pushes the Mac's own data back.
final class MacBLECentral: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    enum Status: Equatable {
        case off, searching, connecting, live
    }

    var onPhoneSnapshot: ((ReporterSnapshot) -> Void)?
    /// Exact iPhone % from the standard Bluetooth Battery Service (if the iPhone offers it).
    var onPhoneExactLevel: ((Int) -> Void)?

    private static let batteryService = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")
    private var batteryCharacteristic: CBCharacteristic?
    /// Characteristics the iPhone's Battery Service offers (diagnostics).
    private(set) var batteryServiceInfo = "" 
    var onStatusChange: ((Status) -> Void)?

    private var central: CBCentralManager!
    private var phone: CBPeripheral?
    private var phoneCharacteristic: CBCharacteristic?
    private var macCharacteristic: CBCharacteristic?
    private var pollTimer: Timer?
    private var writeQueue: [Data] = []
    private var messageID: UInt8 = 0
    private var pendingSnapshot: ReporterSnapshot?
    private let knownPhoneKey = "bluetoothPhoneIdentifier"

    private(set) var status: Status = .off {
        didSet { if status != oldValue { onStatusChange?(status) } }
    }

    /// How often to ask the iPhone for a fresh reading while connected.
    var pollInterval: TimeInterval = 5

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    /// Sends the Mac's snapshot to the iPhone (queued until connected).
    func send(_ snapshot: ReporterSnapshot) {
        pendingSnapshot = snapshot
        guard let phone, phone.state == .connected, macCharacteristic != nil else { return }
        messageID &+= 1
        writeQueue = BLEWire.chunks(BLEWire.encode(snapshot), messageID: messageID)
        writeNext()
    }

    func readPhoneNow() {
        guard let phone, phone.state == .connected else { return }
        if let batteryCharacteristic { phone.readValue(for: batteryCharacteristic) }
        if let phoneCharacteristic { phone.readValue(for: phoneCharacteristic) }
    }

    // MARK: Central

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            status = .off
            return
        }
        if let saved = AppGroup.defaults.string(forKey: knownPhoneKey),
           let uuid = UUID(uuidString: saved),
           let known = central.retrievePeripherals(withIdentifiers: [uuid]).first {
            connect(known)
        }
        startScanning()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        if let phone, phone.state == .connected { return }
        if let phone, phone.identifier != peripheral.identifier { central.cancelPeripheralConnection(phone) }
        connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        central.stopScan()
        AppGroup.defaults.set(peripheral.identifier.uuidString, forKey: knownPhoneKey)
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        reconnect()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        pollTimer?.invalidate()
        pollTimer = nil
        phoneCharacteristic = nil
        macCharacteristic = nil
        batteryCharacteristic = nil
        writeQueue.removeAll()
        reconnect()
    }

    // MARK: Peripheral

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let battery = peripheral.services?.first(where: { $0.uuid == Self.batteryService }) {
            peripheral.discoverCharacteristics([Self.batteryLevel], for: battery)
        }
        guard let service = peripheral.services?.first(where: { $0.uuid == BLEWire.serviceUUID }) else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverCharacteristics([BLEWire.phoneSnapshotUUID, BLEWire.macSnapshotUUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if service.uuid == Self.batteryService {
            batteryServiceInfo = (service.characteristics ?? []).map { "\($0.uuid.uuidString)[\($0.properties.rawValue)]" }.joined(separator: ",")
            if let level = service.characteristics?.first(where: { $0.uuid == Self.batteryLevel }) {
                batteryCharacteristic = level
                if level.properties.contains(.notify) { peripheral.setNotifyValue(true, for: level) }
                peripheral.readValue(for: level)
            }
            return
        }
        for characteristic in service.characteristics ?? [] {
            if characteristic.uuid == BLEWire.phoneSnapshotUUID {
                phoneCharacteristic = characteristic
                peripheral.setNotifyValue(true, for: characteristic) // also triggers pairing the first time
            } else if characteristic.uuid == BLEWire.macSnapshotUUID {
                macCharacteristic = characteristic
            }
        }
        status = .live
        readPhoneNow()
        if let pendingSnapshot { send(pendingSnapshot) }

        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            self?.readPhoneNow()
        }
        pollTimer?.tolerance = 10
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if error == nil, characteristic.uuid == Self.batteryLevel,
           let byte = characteristic.value?.first, byte <= 100 {
            onPhoneExactLevel?(Int(byte))
            return
        }
        guard error == nil, characteristic.uuid == BLEWire.phoneSnapshotUUID,
              let value = characteristic.value else { return }
        if value.count <= 1 {          // "battery changed" ping from the iPhone
            readPhoneNow()
            return
        }
        if let snapshot = BLEWire.decode(value) { onPhoneSnapshot?(snapshot) }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if error != nil {
            writeQueue.removeAll()
            return
        }
        if writeQueue.isEmpty {
            pendingSnapshot = nil
        } else {
            writeNext()
        }
    }

    // MARK: Helpers

    private func connect(_ peripheral: CBPeripheral) {
        phone = peripheral
        peripheral.delegate = self
        status = .connecting
        central.connect(peripheral, options: nil)
    }

    /// A pending `connect` never times out, so the Mac reconnects as soon as the iPhone is back in range.
    private func reconnect() {
        guard central.state == .poweredOn else { return }
        status = .searching
        if let phone { central.connect(phone, options: nil) }
        startScanning()
    }

    private func startScanning() {
        if status != .connecting { status = .searching }
        central.scanForPeripherals(withServices: [BLEWire.serviceUUID], options: nil)
    }

    private func writeNext() {
        guard let phone, let macCharacteristic, !writeQueue.isEmpty else { return }
        phone.writeValue(writeQueue.removeFirst(), for: macCharacteristic, type: .withResponse)
    }
}
