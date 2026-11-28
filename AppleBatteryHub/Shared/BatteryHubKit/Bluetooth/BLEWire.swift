import Foundation
import CoreBluetooth

/// Bluetooth Low Energy link between Mac and iPhone (public CoreBluetooth API).
///
/// iPhone = GATT peripheral (keeps working in the background via the `bluetooth-peripheral` mode).
/// Mac    = central (the menu bar app is always running).
///  • `phoneSnapshot` (read + notify): the Mac reads it every minute; iOS wakes our app for a
///    moment to answer with a *fresh* UIDevice battery reading.
///  • `macSnapshot` (write): the Mac pushes its own battery + AirPods whenever they change.
/// Both characteristics require encryption, so only a paired Mac can read or write them.
public enum BLEWire {
    public static let serviceUUID       = CBUUID(string: "6B7A1F00-3C2E-4B8D-9E5A-0B1A77E1B001")
    public static let phoneSnapshotUUID = CBUUID(string: "6B7A1F01-3C2E-4B8D-9E5A-0B1A77E1B001")
    public static let macSnapshotUUID   = CBUUID(string: "6B7A1F02-3C2E-4B8D-9E5A-0B1A77E1B001")

    /// Payload bytes per write chunk (plus a 3-byte header).
    public static let chunkSize = 150

    struct WireDevice: Codable {
        var i: String      // id ("=" means the reporter itself)
        var n: String      // name
        var k: String      // kind
        var l: Int?        // level
        var c: Int?        // charging 1/0
        var m: Int?        // low power 1
        var t: Int         // updatedAt (unix)
        var x: String?     // detail
    }

    struct WireSnapshot: Codable {
        var r: String
        var n: String
        var p: String
        var t: Int
        var d: [WireDevice]
    }

    public static func encode(_ s: ReporterSnapshot) -> Data {
        let wire = WireSnapshot(
            r: s.reporterID, n: s.reporterName, p: s.platform,
            t: Int(s.publishedAt.timeIntervalSince1970),
            d: s.devices.map { d in
                WireDevice(i: d.id == s.reporterID ? "=" : d.id,
                           n: d.name, k: d.kind.rawValue, l: d.level,
                           c: d.isCharging.map { $0 ? 1 : 0 },
                           m: d.isLowPowerMode ? 1 : nil,
                           t: Int(d.updatedAt.timeIntervalSince1970),
                           x: d.detail)
            })
        return (try? JSONEncoder().encode(wire)) ?? Data()
    }

    public static func decode(_ data: Data) -> ReporterSnapshot? {
        guard let w = try? JSONDecoder().decode(WireSnapshot.self, from: data) else { return nil }
        let devices = w.d.map { d in
            DeviceBattery(id: d.i == "=" ? w.r : d.i,
                          name: d.n,
                          kind: DeviceKind(rawValue: d.k) ?? .other,
                          level: d.l,
                          isCharging: d.c.map { $0 == 1 },
                          isLowPowerMode: d.m == 1,
                          updatedAt: Date(timeIntervalSince1970: TimeInterval(d.t)),
                          reportedBy: w.r,
                          detail: d.x)
        }
        return ReporterSnapshot(reporterID: w.r, reporterName: w.n, platform: w.p,
                                publishedAt: Date(timeIntervalSince1970: TimeInterval(w.t)), devices: devices)
    }

    /// Splits a payload into `[messageID, index, count] + bytes` chunks.
    public static func chunks(_ data: Data, messageID: UInt8) -> [Data] {
        let bytes = [UInt8](data)
        let count = max(1, (bytes.count + chunkSize - 1) / chunkSize)
        return (0..<count).map { i in
            let slice = bytes[(i * chunkSize)..<min(bytes.count, (i + 1) * chunkSize)]
            return Data([messageID, UInt8(i), UInt8(count)] + Array(slice))
        }
    }
}

/// Re-joins chunks produced by `BLEWire.chunks`.
public final class ChunkAssembler {
    private var messageID: UInt8?
    private var parts: [Int: Data] = [:]
    private var count = 0

    public init() {}

    /// Returns the full payload once every chunk of a message has arrived.
    public func add(_ chunk: Data) -> Data? {
        let bytes = [UInt8](chunk)
        guard bytes.count >= 3 else { return nil }
        let id = bytes[0], index = Int(bytes[1]), total = Int(bytes[2])
        if id != messageID {
            messageID = id
            parts = [:]
            count = total
        }
        parts[index] = Data(bytes[3...])
        guard parts.count == count else { return nil }
        var full = Data()
        for i in 0..<count {
            guard let p = parts[i] else { return nil }
            full.append(p)
        }
        messageID = nil
        parts = [:]
        return full
    }
}
