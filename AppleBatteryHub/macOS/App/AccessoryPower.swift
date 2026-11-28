import Foundation

/// One part of an accessory (AirPods Left / Right / Case) as macOS's power manager reports it:
/// exact percentage plus its own charging state – the same per-part data Apple's Batteries widget shows.
/// Read with Apple's `pmset -g accps` tool (public, read-only, takes a few milliseconds).
struct AccessoryPowerPart: Equatable {
    var name: String
    var id: Int
    var level: Int
    var state: String

    /// true = charging / in the case on power, false = discharging (in your ear), nil = unknown.
    var isCharging: Bool? {
        let s = state.lowercased()
        if s.contains("discharging") { return false }
        if s.contains("charging") || s.contains("charged") || s.contains("ac attached") { return true }
        return nil
    }

    var isCase: Bool { AccessoryPower.normalized(name).hasSuffix("case") }
}

enum AccessoryPower {
    static func read() -> [AccessoryPowerPart] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "accps"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        // pmset doesn't always print UTF-8 (the ’ in "Nilesh’s" can come out in Mac Roman).
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .macOSRoman) ?? ""
        return parse(text)
    }

    /// Lines look like: ` -Nilesh’s AirPods Pro Case (id=31202602)\t62%; discharging present: true`
    static func parse(_ text: String) -> [AccessoryPowerPart] {
        guard let regex = try? NSRegularExpression(
            pattern: #"^\s*-(.+?) \(id=(\d+)\)\s+(\d+)%;\s*(.*?)(?:\s+present:.*)?$"#,
            options: [.anchorsMatchLines]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let name = ns.substring(with: m.range(at: 1))
            guard !name.hasPrefix("InternalBattery"),
                  let id = Int(ns.substring(with: m.range(at: 2))),
                  let level = Int(ns.substring(with: m.range(at: 3))) else { return nil }
            return AccessoryPowerPart(name: name, id: id, level: level, state: ns.substring(with: m.range(at: 4)))
        }
    }

    /// Letters and digits only, so apostrophe/encoding differences never break matching.
    static func normalized(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII })
    }
}
