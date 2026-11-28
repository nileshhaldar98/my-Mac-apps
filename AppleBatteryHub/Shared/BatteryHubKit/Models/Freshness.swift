import Foundation

/// How trustworthy a reading is, based purely on its age.
/// Every UI shows the age next to the value, so nothing ever looks "live" when it isn't.
public enum Freshness: Sendable {
    /// Measured in the last 2 minutes.
    case live
    /// Measured in the last 10 minutes.
    case recent
    /// Older than 10 minutes – shown dimmed with its age.
    case stale

    public init(age: TimeInterval) {
        switch age {
        case ..<120:  self = .live
        case ..<600:  self = .recent
        default:      self = .stale
        }
    }
}

public extension DeviceBattery {
    func age(at now: Date = .now) -> TimeInterval { max(0, now.timeIntervalSince(updatedAt)) }

    func freshness(at now: Date = .now) -> Freshness { Freshness(age: age(at: now)) }

    /// Compact age used in widgets: "Now", "4m", "2h", "3d".
    func shortAge(at now: Date = .now) -> String {
        let s = Int(age(at: now))
        switch s {
        case ..<60:     return "Now"
        case ..<3600:   return "\(s / 60)m"
        case ..<86_400: return "\(s / 3600)h"
        default:        return "\(s / 86_400)d"
        }
    }

    /// Longer age used in the apps: "Updated just now", "Updated 4 min ago", "Updated 10:42".
    func longAge(at now: Date = .now) -> String {
        let s = age(at: now)
        if s < 60 { return "Updated just now" }
        if s < 3600 { return "Updated \(Int(s / 60)) min ago" }
        let f = DateFormatter()
        f.doesRelativeDateFormatting = true
        f.dateStyle = Calendar.current.isDateInToday(updatedAt) ? .none : .short
        f.timeStyle = .short
        return "Updated \(f.string(from: updatedAt))"
    }

    /// Status line, e.g. "Charging", "Low Power Mode", "Unavailable".
    var statusText: String? {
        guard isAvailable else { return "Unavailable" }
        if isCharging == true { return (level ?? 0) >= 100 ? "Charged" : "Charging" }
        if isLowPowerMode { return "Low Power Mode" }
        return nil
    }
}

public extension Array where Element == DeviceBattery {
    /// Native-widget ordering. The *other* main device comes first (MacBook on iPhone, iPhone on Mac),
    /// then this device, then AirPods, Watch, iPad and accessories.
    func prioritized(localReporterID: String?) -> [DeviceBattery] {
        func rank(_ d: DeviceBattery) -> Int {
            let isLocal = d.reportedBy == localReporterID && (d.kind == .mac || d.kind == .iPhone || d.kind == .iPad)
            #if os(macOS)
            if d.kind == .iPhone { return 0 }
            if d.kind == .mac { return isLocal ? 1 : 2 }
            #else
            if d.kind == .mac { return 0 }
            if d.kind == .iPhone || d.kind == .iPad, isLocal { return 1 }
            if d.kind == .iPhone { return 2 }
            #endif
            return d.kind.basePriority + 2
        }
        return sorted { a, b in
            let ra = rank(a), rb = rank(b)
            if ra != rb { return ra < rb }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

public extension Array where Element == DeviceBattery {
    /// Only what's visible (level, charging, status) – used to skip redraws when nothing changed.
    var displayFingerprint: String {
        map { "\($0.id):\($0.level ?? -1):\($0.isCharging.map { $0 ? 1 : 0 } ?? -1):\($0.isLowPowerMode):\($0.detail ?? "")" }
            .sorted().joined(separator: "|")
    }
}

public extension DeviceBattery {
    /// A remembered (not live) reading, e.g. AirPods in a closed case. Its age is shown after 1 minute.
    func isLastKnown(at now: Date = .now) -> Bool {
        (detail == "Last seen" || detail == "In case") && age(at: now) > 60
    }
}
