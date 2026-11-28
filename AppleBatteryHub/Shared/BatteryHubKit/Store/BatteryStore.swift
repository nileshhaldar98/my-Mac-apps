import Foundation

/// Local cache shared between an app and its widgets.
/// Holds one JSON file per reporter (this device + every remote device that synced).
public final class BatteryStore: @unchecked Sendable {
    public static let shared = BatteryStore()

    private let fm = FileManager.default
    private let queue = DispatchQueue(label: "BatteryStore")
    private let directory: URL

    public init(directory: URL = AppGroup.containerURL.appendingPathComponent("Snapshots", isDirectory: true)) {
        self.directory = directory
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    // MARK: Write

    /// Saves a snapshot if it is newer than what we already hold for that reporter.
    /// Returns `true` when something changed.
    @discardableResult
    public func save(_ snapshot: ReporterSnapshot) -> Bool {
        queue.sync {
            let url = fileURL(for: snapshot.reporterID)
            if let existing = read(url) {
                if existing == snapshot { return false }
                if existing.publishedAt > snapshot.publishedAt { return false } // never replace newer with older
            }
            guard let data = try? JSONEncoder.batteryHub.encode(snapshot) else { return false }
            do {
                try data.write(to: url, options: [.atomic])
                return true
            } catch {
                return false
            }
        }
    }

    /// Saves many snapshots, skipping our own (we are the authority for local data).
    @discardableResult
    public func merge(remote snapshots: [ReporterSnapshot], localReporterID: String) -> Bool {
        var changed = false
        for s in snapshots where s.reporterID != localReporterID {
            if save(s) { changed = true }
        }
        return changed
    }

    // MARK: Read

    public func snapshot(for reporterID: String) -> ReporterSnapshot? {
        queue.sync { read(fileURL(for: reporterID)) }
    }

    public func allSnapshots() -> [ReporterSnapshot] {
        queue.sync {
            let files = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            return files.filter { $0.pathExtension == "json" }.compactMap(read)
        }
    }

    /// Every known device, de-duplicated (newest reading wins) and in native-widget order.
    public func allDevices(localReporterID: String? = LocalIdentity.reporterID) -> [DeviceBattery] {
        var byID: [String: DeviceBattery] = [:]
        for snap in allSnapshots() {
            for d in snap.devices {
                if let existing = byID[d.id], existing.updatedAt >= d.updatedAt { continue }
                byID[d.id] = d
            }
        }
        // The same iPhone/iPad/Mac can show up twice if it got a new identity (e.g. after a
        // reinstall that reset its name). Keep only the newest entry per kind – one of each.
        var newestMain: [String: DeviceBattery] = [:]
        for d in byID.values where [.mac, .iPhone, .iPad].contains(d.kind) {
            let key = d.kind.rawValue
            if let existing = newestMain[key], existing.updatedAt >= d.updatedAt { continue }
            newestMain[key] = d
        }
        byID = byID.filter { _, d in
            guard [.mac, .iPhone, .iPad].contains(d.kind) else { return true }
            return newestMain[d.kind.rawValue]?.id == d.id
        }

        // Drop accessories nobody has reported for a week (e.g. sold AirPods).
        let cutoff = Date.now.addingTimeInterval(-7 * 86_400)
        let devices = byID.values
            .filter { $0.kind == .mac || $0.kind == .iPhone || $0.kind == .iPad || $0.updatedAt > cutoff }
            .map { d -> DeviceBattery in
                // Plugging/unplugging can't be seen once the other device is out of reach, so after
                // 3 minutes without news don't keep showing a possibly wrong ⚡ – show the level only.
                guard d.reportedBy != localReporterID,
                      [.mac, .iPhone, .iPad].contains(d.kind),
                      Date.now.timeIntervalSince(d.updatedAt) > 180 else { return d }
                var d = d
                d.isCharging = nil
                return d
            }
        return Array(devices).prioritized(localReporterID: localReporterID)
    }

    /// Time of the most recent successful sync with the shared store.
    public var lastSyncDate: Date? {
        get { AppGroup.defaults.object(forKey: "lastSyncDate") as? Date }
        set { AppGroup.defaults.set(newValue, forKey: "lastSyncDate") }
    }

    public var lastSyncError: String? {
        get { AppGroup.defaults.string(forKey: "lastSyncError") }
        set { AppGroup.defaults.set(newValue, forKey: "lastSyncError") }
    }

    // MARK: Private

    private func fileURL(for reporterID: String) -> URL {
        let safe = reporterID.replacingOccurrences(of: "/", with: "_")
        return directory.appendingPathComponent(safe).appendingPathExtension("json")
    }

    private func read(_ url: URL) -> ReporterSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder.batteryHub.decode(ReporterSnapshot.self, from: data)
    }
}
