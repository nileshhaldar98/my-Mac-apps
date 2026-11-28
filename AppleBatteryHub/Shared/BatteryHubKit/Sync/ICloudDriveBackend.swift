import Foundation

/// Free sync: each device writes `<reporterID>.json` into `iCloud Drive/Battery Hub/`
/// and reads the other files. iCloud Drive does the transport, so there is no server,
/// no CloudKit container and no paid developer account. Typical delay: seconds to a few minutes.
public struct ICloudDriveBackend: SyncBackend {
    public let name = "iCloud Drive"

    public init() {}

    public func publish(_ snapshot: ReporterSnapshot) async throws {
        let data = try JSONEncoder.batteryHub.encode(snapshot)
        try SharedFolder.withAccess { folder in
            let url = folder.appendingPathComponent(fileName(for: snapshot.reporterID))
            try coordinatedWrite(data, to: url)
        }
    }

    public func fetchAll() async throws -> [ReporterSnapshot] {
        try SharedFolder.withAccess { folder in
            let fm = FileManager.default
            let names = try fm.contentsOfDirectory(atPath: folder.path)
            var result: [ReporterSnapshot] = []
            for raw in names {
                // Files not yet downloaded can appear as ".name.json.icloud" placeholders.
                var name = raw
                if name.hasPrefix("."), name.hasSuffix(".icloud") {
                    name = String(name.dropFirst().dropLast(".icloud".count))
                }
                guard name.hasSuffix(".json"), !name.hasPrefix(".") else { continue }
                let url = folder.appendingPathComponent(name)
                try? fm.startDownloadingUbiquitousItem(at: url)
                guard let data = coordinatedRead(url),
                      let snap = try? JSONDecoder.batteryHub.decode(ReporterSnapshot.self, from: data) else { continue }
                result.append(snap)
            }
            return result
        }
    }

    // MARK: Helpers

    private func fileName(for reporterID: String) -> String {
        reporterID.replacingOccurrences(of: "/", with: "_") + ".json"
    }

    private func coordinatedWrite(_ data: Data, to url: URL) throws {
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
            do { try data.write(to: target, options: .atomic) } catch { writeError = error }
        }
        if let e = coordinationError { throw e }
        if let e = writeError { throw e }
    }

    private func coordinatedRead(_ url: URL) -> Data? {
        var coordinationError: NSError?
        var data: Data?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { target in
            data = try? Data(contentsOf: target)
        }
        return data
    }
}
