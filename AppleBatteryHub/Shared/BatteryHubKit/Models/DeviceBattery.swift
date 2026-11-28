import Foundation

/// The kind of Apple device a battery reading belongs to.
/// Drives the SF Symbol glyph and the sort priority in every UI.
public enum DeviceKind: String, Codable, CaseIterable, Sendable {
    case mac
    case iPhone
    case iPad
    case appleWatch
    case airPods
    case airPodLeft
    case airPodRight
    case airPodsCase
    case headphones
    case keyboard
    case mouse
    case trackpad
    case other

    /// SF Symbol used inside the battery ring (same glyphs Apple uses in its Batteries widget).
    public var symbolName: String {
        switch self {
        case .mac:         return "laptopcomputer"
        case .iPhone:      return "iphone"
        case .iPad:        return "ipad"
        case .appleWatch:  return "applewatch"
        case .airPods:     return "airpodspro"
        case .airPodLeft:  return "airpodpro.left"
        case .airPodRight: return "airpodpro.right"
        case .airPodsCase: return "airpodspro.chargingcase.wireless.fill"
        case .headphones:  return "headphones"
        case .keyboard:    return "keyboard"
        case .mouse:       return "magicmouse"
        case .trackpad:    return "hand.point.up.left"
        case .other:       return "battery.75percent"
        }
    }

    /// Unknown kinds from a newer app version decode as `.other` instead of failing.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = DeviceKind(rawValue: raw) ?? .other
    }

    /// Lower number = shown first.
    var basePriority: Int {
        switch self {
        case .mac, .iPhone: return 0
        case .airPods:      return 2
        case .airPodLeft:   return 2
        case .airPodRight:  return 3
        case .airPodsCase:  return 4
        case .appleWatch:   return 5
        case .iPad:         return 6
        case .headphones:   return 7
        case .keyboard, .mouse, .trackpad: return 8
        case .other:        return 9
        }
    }
}

/// One battery reading for one device, as published by whichever device measured it.
public struct DeviceBattery: Codable, Hashable, Identifiable, Sendable {
    /// Stable identifier, e.g. `mac-<uuid>`, `ios-<uuid>`, `bt-<address>`.
    public var id: String
    public var name: String
    public var kind: DeviceKind
    /// 0...100, or `nil` when the platform could not provide a reading.
    /// `nil` is shown as "Unavailable" – we never guess.
    public var level: Int?
    /// `nil` when charging state is unknown (e.g. most Bluetooth accessories).
    public var isCharging: Bool?
    public var isLowPowerMode: Bool
    /// When the value was actually measured on the reporting device.
    public var updatedAt: Date
    /// Which device measured this reading (the reporter's id).
    public var reportedBy: String
    /// Optional extra line, e.g. "L 80% · R 78%" for AirPods.
    public var detail: String?

    public init(id: String,
                name: String,
                kind: DeviceKind,
                level: Int?,
                isCharging: Bool?,
                isLowPowerMode: Bool = false,
                updatedAt: Date = .now,
                reportedBy: String,
                detail: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.level = level.map { min(100, max(0, $0)) }
        self.isCharging = isCharging
        self.isLowPowerMode = isLowPowerMode
        self.updatedAt = updatedAt
        self.reportedBy = reportedBy
        self.detail = detail
    }

    public var isAvailable: Bool { level != nil }

    /// 0.0 ... 1.0 for rings and gauges.
    public var fraction: Double { Double(level ?? 0) / 100.0 }

    public var levelText: String {
        guard let level else { return "—" }
        return "\(level)%"
    }
}

/// Everything one device (Mac, iPhone or iPad) knows first-hand at one moment.
/// Each reporter writes only its own snapshot, so two devices can never overwrite each other.
public struct ReporterSnapshot: Codable, Hashable, Identifiable, Sendable {
    public var id: String { reporterID }
    public var reporterID: String
    public var reporterName: String
    public var platform: String
    public var publishedAt: Date
    public var devices: [DeviceBattery]
    public var schemaVersion: Int

    public init(reporterID: String, reporterName: String, platform: String,
                publishedAt: Date = .now, devices: [DeviceBattery], schemaVersion: Int = 1) {
        self.reporterID = reporterID
        self.reporterName = reporterName
        self.platform = platform
        self.publishedAt = publishedAt
        self.devices = devices
        self.schemaVersion = schemaVersion
    }
}

public extension JSONEncoder {
    static var batteryHub: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
}

public extension JSONDecoder {
    static var batteryHub: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
