import CoreBluetooth
import UIKit
import WidgetKit
import BatteryHubKit

/// The iPhone side of the Bluetooth link. Runs in the background thanks to the
/// `bluetooth-peripheral` background mode and CoreBluetooth state restoration.
final class PhoneBLEPeripheral: NSObject, CBPeripheralManagerDelegate {
    static let shared = PhoneBLEPeripheral()

    /// Called on the main queue when the Mac pushed new data.
    var onRemoteUpdate: (() -> Void)?

    private var manager: CBPeripheralManager?
    private var phoneCharacteristic: CBMutableCharacteristic?
    private var readValue = Data()
    private let assembler = ChunkAssembler()
    private var lastWidgetReload = Date.distantPast
    private(set) var lastMacContact: Date?

    func start() {
        guard manager == nil else { return }
        manager = CBPeripheralManager(delegate: self, queue: .main, options: [
            CBPeripheralManagerOptionRestoreIdentifierKey: "BatteryHubPeripheral"
        ])
    }

    /// While the app is open, tell a connected Mac right away that the battery changed.
    func notifyChange() {
        guard let manager, manager.state == .poweredOn, let phoneCharacteristic else { return }
        _ = manager.updateValue(Data([1]), for: phoneCharacteristic, onSubscribedCentrals: nil)
    }

    // MARK: CBPeripheralManagerDelegate

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard peripheral.state == .poweredOn else { return }
        if phoneCharacteristic == nil { addService(to: peripheral) }
        if !peripheral.isAdvertising {
            peripheral.startAdvertising([
                CBAdvertisementDataServiceUUIDsKey: [BLEWire.serviceUUID],
                CBAdvertisementDataLocalNameKey: "Battery Hub",
            ])
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
        guard let services = dict[CBPeripheralManagerRestoredStateServicesKey] as? [CBMutableService],
              let service = services.first(where: { $0.uuid == BLEWire.serviceUUID }) else { return }
        phoneCharacteristic = service.characteristics?
            .first { $0.uuid == BLEWire.phoneSnapshotUUID } as? CBMutableCharacteristic
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard request.characteristic.uuid == BLEWire.phoneSnapshotUUID else {
            peripheral.respond(to: request, withResult: .attributeNotFound)
            return
        }
        if request.offset == 0 { readValue = freshPhoneValue() }
        guard request.offset <= readValue.count else {
            peripheral.respond(to: request, withResult: .invalidOffset)
            return
        }
        request.value = readValue.subdata(in: request.offset..<readValue.count)
        peripheral.respond(to: request, withResult: .success)
        lastMacContact = .now
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        let before = BatteryStore.shared.allDevices().displayFingerprint
        for request in requests where request.characteristic.uuid == BLEWire.macSnapshotUUID {
            guard let value = request.value,
                  let payload = assembler.add(value),
                  var snapshot = BLEWire.decode(payload) else { continue }
            let me = LocalIdentity.reporterID
            if let exact = snapshot.devices.first(where: { $0.id == me && $0.detail == "exact" }), let level = exact.level {
                PreciseBattery.record(level)
            }
            snapshot.devices.removeAll { $0.id == me }
            BatteryStore.shared.save(snapshot)
        }
        let changed = BatteryStore.shared.allDevices().displayFingerprint != before
        if let first = requests.first { peripheral.respond(to: first, withResult: .success) }
        lastMacContact = .now
        if changed {
            reloadWidgets(minimumGap: 0)
            onRemoteUpdate?()
        }
    }

    // MARK: Helpers

    private func addService(to peripheral: CBPeripheralManager) {
        let phone = CBMutableCharacteristic(type: BLEWire.phoneSnapshotUUID,
                                            properties: [.read, .notify],
                                            value: nil,
                                            permissions: [.readEncryptionRequired])
        let mac = CBMutableCharacteristic(type: BLEWire.macSnapshotUUID,
                                          properties: [.write],
                                          value: nil,
                                          permissions: [.writeEncryptionRequired])
        let service = CBMutableService(type: BLEWire.serviceUUID, primary: true)
        service.characteristics = [phone, mac]
        peripheral.add(service)
        phoneCharacteristic = phone
    }

    /// Measures the battery right now (we're on the main queue).
    private func freshPhoneValue() -> Data {
        let before = BatteryStore.shared.allDevices().displayFingerprint
        let snapshot = MainActor.assumeIsolated { LocalCollector.snapshot() }
        BatteryStore.shared.save(snapshot)
        if BatteryStore.shared.allDevices().displayFingerprint != before {
            reloadWidgets(minimumGap: 0)
            onRemoteUpdate?()
        }
        return BLEWire.encode(snapshot)
    }

    /// iOS allows a background app only a few dozen widget redraws per day, so spend them where
    /// it matters: charging / in-case changes redraw immediately, percentage-only changes at most
    /// every 15 minutes (the app itself always shows live values).
    private var lastChargingFingerprint: String?

    private func reloadWidgets(minimumGap: TimeInterval) {
        let devices = BatteryStore.shared.allDevices()
        let charging = devices.map { "\($0.id):\($0.isAvailable):\($0.isCharging == true)" }.sorted().joined()
        let chargingChanged = charging != lastChargingFingerprint
        lastChargingFingerprint = charging
        guard chargingChanged || Date.now.timeIntervalSince(lastWidgetReload) >= 15 * 60 else { return }
        lastWidgetReload = .now
        WidgetCenter.shared.reloadAllTimelines()
    }
}
