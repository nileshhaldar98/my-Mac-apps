// Sweep — a native macOS storage manager & cleaner (SwiftUI). Build with build.sh; no Xcode project needed.
// Scans caches, logs, temp files, developer junk, app leftovers, installers,
// large files, iOS files and the Trash. Shows every item with its full path,
// size and age; you tick what to remove and it moves them to the Trash
// (or deletes permanently if you choose).

import SwiftUI
import AppKit
import Charts
import CryptoKit
import ImageIO
import Combine

// MARK: - Model

enum CategoryID: String, CaseIterable, Identifiable, Sendable {
    case caches, logs, temp, dev, residue, installers, large, ios, trash
    var id: String { rawValue }

    var title: String {
        switch self {
        case .caches: return "App Caches"
        case .logs: return "Logs & Crash Reports"
        case .temp: return "Temporary Files"
        case .dev: return "Developer Junk"
        case .residue: return "App Leftovers"
        case .installers: return "Installers in Downloads"
        case .large: return "Large Files"
        case .ios: return "iPhone & iPad Files"
        case .trash: return "Trash"
        }
    }

    var symbol: String {
        switch self {
        case .caches: return "square.stack.3d.up"
        case .logs: return "doc.text"
        case .temp: return "clock.arrow.circlepath"
        case .dev: return "hammer"
        case .residue: return "puzzlepiece.extension"
        case .installers: return "shippingbox"
        case .large: return "scalemass"
        case .ios: return "iphone"
        case .trash: return "trash"
        }
    }

    var blurb: String {
        switch self {
        case .caches:
            return "Files apps keep so they load faster. Apps rebuild them when needed, so clearing them is safe, though an app may be slower the first time you open it. Apple system caches start unticked."
        case .logs:
            return "Diagnostic logs and crash reports written by apps and macOS. Safe to remove."
        case .temp:
            return "Your user temp folder. Only items untouched for 3 days or more are listed, so files apps are using right now are left alone."
        case .dev:
            return "Xcode build data, simulator caches and package-manager caches (npm, Gradle, ~/.cache). They rebuild or re-download when needed. Archives, simulators and emulators start unticked."
        case .residue:
            return "Support files, preferences and containers that don't belong to any app installed on this Mac and haven't changed in 60 days. Matching is a best guess, so everything here starts unticked. Check each one."
        case .installers:
            return "Disk images and installer packages (.dmg, .pkg, .xip, .iso) in Downloads. Ones older than a week start ticked."
        case .large:
            return "Files over 500 MB in your home folder, outside app data and libraries. Nothing here starts ticked."
        case .ios:
            return "iPhone and iPad backups (unticked) and downloaded iOS software updates."
        case .trash:
            return "Everything already in your Trash. Cleaning this deletes it permanently."
        }
    }
}

struct CleanItem: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    let name: String
    let detail: String
    let size: Int64
    let modified: Date?
    var selected: Bool
    let risk: String?
    let category: CategoryID

    var info: String {
        var parts = [detail]
        if let risk = risk { parts.append(risk) }
        if let m = modified { parts.append("changed " + relative(m)) }
        return parts.joined(separator: " · ")
    }

    func matches(_ q: String) -> Bool {
        let q = q.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty || name.lowercased().contains(q) || url.path.lowercased().contains(q)
    }
}

struct ScanResult: Sendable {
    var items: [CleanItem]
    var blocked: Int
    var error: String?
}

struct CleanResult {
    var count: Int
    var freed: Int64
    var trashed: Int64
    var failures: [String]
}

struct DiskInfo {
    var total: Int64
    var free: Int64

    static func current() -> DiskInfo? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let t = v.volumeTotalCapacity,
              let f = v.volumeAvailableCapacityForImportantUsage else { return nil }
        return DiskInfo(total: Int64(t), free: f)
    }
}

enum ScanState { case idle, scanning, done, failed }

func fmt(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func relative(_ date: Date) -> String {
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .full
    return f.localizedString(for: date, relativeTo: Date())
}

/// Minimal palette: one calm accent plus a few soft colours for charts and warnings.
enum Theme {
    static let accent = Color(red: 0.20, green: 0.72, blue: 0.64)   // teal
    static let indigo = Color(red: 0.42, green: 0.49, blue: 0.95)
    static let amber  = Color(red: 0.97, green: 0.68, blue: 0.28)
    static let coral  = Color(red: 0.95, green: 0.43, blue: 0.43)
    static let sky    = Color(red: 0.33, green: 0.67, blue: 0.95)
    static let violet = Color(red: 0.66, green: 0.50, blue: 0.93)
    static let leaf   = Color(red: 0.50, green: 0.79, blue: 0.44)
    static let rose   = Color(red: 0.93, green: 0.48, blue: 0.70)
    static let palette: [Color] = [accent, indigo, amber, sky, violet, coral, leaf, rose]
    static let surface = Color.primary.opacity(0.045)
    static let stroke = Color.primary.opacity(0.08)
    /// Teal while there's room, amber when getting full, coral when nearly full.
    static func usage(_ f: Double) -> Color { f > 0.9 ? coral : (f > 0.75 ? amber : accent) }
}

extension Color {
    static let ink = Color.primary                      // black in light mode, white in dark
    static let usedGray = Color.primary.opacity(0.35)
    static let track = Color.primary.opacity(0.08)
}

// MARK: - Scanner (runs off the main thread)

struct ScanError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct Candidate {
    let url: URL
    let name: String
    let detail: String
    let selected: Bool
    let risk: String?
}

struct AppIndex {
    var ids = Set<String>()
    var names = Set<String>()
    var vendors = Set<String>()
    var count = 0
}

enum Scanner {
    static let day: TimeInterval = 86_400

    static func list(_ dir: URL) throws -> [URL] {
        let skip: Set<String> = [".DS_Store", ".localized", ".com.apple.timemachine.supported"]
        return try FileManager.default
            .contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [])
            .filter { !skip.contains($0.lastPathComponent) }
    }

    static func listOK(_ dir: URL) -> [URL] { (try? list(dir)) ?? [] }

    static func modified(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    static func olderThan(_ url: URL, days: Double) -> Bool {
        guard let m = modified(url) else { return false }
        return m < Date().addingTimeInterval(-days * day)
    }

    static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Allocated size on disk. nil = macOS refused access.
    static func size(of url: URL) -> Int64? {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let v = try? url.resourceValues(forKeys: keys) else { return nil }
        if v.isSymbolicLink == true { return 0 }
        if v.isDirectory != true { return Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0) }
        guard (try? FileManager.default.contentsOfDirectory(atPath: url.path)) != nil else { return nil }
        var total: Int64 = 0
        if let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) {
            var seen = 0
            for case let f as URL in e {
                seen += 1
                if seen % 2000 == 0 && Task.isCancelled { return nil }
                if let r = try? f.resourceValues(forKeys: keys), r.isDirectory != true {
                    total += Int64(r.totalFileAllocatedSize ?? r.fileAllocatedSize ?? 0)
                }
            }
        }
        // An empty folder still counts as junk worth listing.
        return max(total, 4096)
    }

    static func sh(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    static func norm(_ s: String) -> String {
        s.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    static func installedApps(home: URL, running: Set<String>) -> AppIndex {
        var idx = AppIndex()
        var paths = Set(sh("/usr/bin/mdfind", ["kMDItemContentType == \"com.apple.application-bundle\""])
            .split(separator: "\n").map(String.init))
        for d in ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", home.appendingPathComponent("Applications").path] {
            for u in listOK(URL(fileURLWithPath: d)) where u.pathExtension == "app" { paths.insert(u.path) }
        }
        for p in paths {
            let u = URL(fileURLWithPath: p)
            idx.names.insert(norm(u.deletingPathExtension().lastPathComponent))
            guard let b = Bundle(url: u) else { continue }
            if let id = b.bundleIdentifier?.lowercased() { add(id: id, to: &idx) }
            if let n = b.object(forInfoDictionaryKey: "CFBundleName") as? String { idx.names.insert(norm(n)) }
        }
        for id in running { add(id: id, to: &idx) }
        idx.count = paths.count
        return idx
    }

    static func add(id: String, to idx: inout AppIndex) {
        idx.ids.insert(id)
        let parts = id.split(separator: ".").map(String.init)
        if parts.count > 2 { idx.vendors.insert(parts[0] + "." + parts[1]) }
        if parts.count > 1 { idx.names.insert(norm(parts[1])) }
    }

    /// "com.vendor.app" style name, or nil for plain folder names.
    static func bundleID(from name: String) -> String? {
        var n = name
        for ext in [".plist", ".savedState", ".binarycookies", ".lockfile"] where n.lowercased().hasSuffix(ext.lowercased()) {
            n = String(n.dropLast(ext.count))
        }
        if n.lowercased().hasPrefix("group.") { n = String(n.dropFirst(6)) }
        if let r = n.range(of: "^[A-Z0-9]{10}\\.", options: .regularExpression) { n.removeSubrange(r) }
        return n.range(of: "^[A-Za-z][A-Za-z0-9_-]*\\.[A-Za-z0-9_-]+(\\.[A-Za-z0-9_.-]+)?$", options: .regularExpression) != nil ? n.lowercased() : nil
    }

    static let systemNames: Set<String> = Set("addressbook callhistorydb callhistorytransactions clouddocs crashreporter dock icloud knowledge mobilesync networkserviceproxy animoji accounts familycircle fileprovider syncservices ubiquity icdd quicklook cloudkit identityservices facetime default caches askpermission contacts dmd siri tips calendars keychains mail messages safari suggestions webkit stocks weather translation shortcuts reminders photos music tv podcasts books notes maps news freeform claude anthropic appstore homekit sharedfilelist screentime callservices assistant applemediaservices voicetrigger diagnostics passkit tccd cloudphotod backgroundtaskmanagement fontregistry".split(separator: " ").map(String.init))

    /// true if the file looks like it belongs to Apple, the system or an installed app.
    static func isOwned(_ name: String, _ idx: AppIndex) -> Bool {
        if let id = bundleID(from: name) {
            if id.hasPrefix("com.apple.") || id.hasPrefix("apple.") { return true }
            for a in idx.ids where a == id || id.hasPrefix(a + ".") || a.hasPrefix(id + ".") { return true }
            let parts = id.split(separator: ".").map(String.init)
            if parts.count >= 2 && idx.vendors.contains(parts[0] + "." + parts[1]) { return true }
            return false
        }
        let base = name.replacingOccurrences(of: ".plist", with: "").replacingOccurrences(of: ".savedState", with: "")
        let k = norm(base)
        if k.count < 3 || systemNames.contains(k) { return true }
        for a in idx.names where !a.isEmpty {
            if a == k || (k.count >= 4 && a.contains(k)) || (a.count >= 4 && k.contains(a)) { return true }
        }
        return false
    }

    static func candidates(_ c: CategoryID, home: URL, running: Set<String>) throws -> [Candidate] {
        let lib = home.appendingPathComponent("Library")
        switch c {
        case .caches:
            return try list(lib.appendingPathComponent("Caches")).map { (u: URL) -> Candidate in
                let apple = u.lastPathComponent.hasPrefix("com.apple.")
                return Candidate(url: u, name: u.lastPathComponent, detail: "Cache folder", selected: !apple,
                                 risk: apple ? "Apple system cache: usually fine, but some rebuild slowly" : nil)
            }

        case .logs:
            var out: [Candidate] = []
            let logs = lib.appendingPathComponent("Logs")
            for u in try list(logs) where u.lastPathComponent != "DiagnosticReports" {
                out.append(Candidate(url: u, name: u.lastPathComponent, detail: "Log", selected: true, risk: nil))
            }
            for u in listOK(logs.appendingPathComponent("DiagnosticReports")) {
                out.append(Candidate(url: u, name: u.lastPathComponent, detail: "Crash or diagnostic report", selected: true, risk: nil))
            }
            return out

        case .temp:
            let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            return listOK(tmp).filter { olderThan($0, days: 3) }.map {
                Candidate(url: $0, name: $0.lastPathComponent, detail: "Temporary item", selected: true, risk: nil)
            }

        case .dev:
            let table: [(String, String, Bool, String?)] = [
                ("Library/Developer/Xcode/DerivedData", "Xcode build data (DerivedData)", true, nil),
                ("Library/Developer/Xcode/iOS DeviceSupport", "iOS device symbols", true, nil),
                ("Library/Developer/Xcode/watchOS DeviceSupport", "watchOS device symbols", true, nil),
                ("Library/Developer/Xcode/UserData/Previews", "SwiftUI preview data", true, nil),
                ("Library/Developer/Xcode/DocumentationCache", "Xcode documentation cache", true, nil),
                ("Library/Developer/CoreSimulator/Caches", "Simulator caches", true, nil),
                ("Library/Developer/Xcode/Archives", "Xcode archives", false, "Keep if you still need these builds for the App Store or TestFlight"),
                ("Library/Developer/CoreSimulator/Devices", "iOS simulators and their data", false, "Removes every simulator and the app data inside it"),
                (".npm/_cacache", "npm package cache", true, nil),
                (".gradle/caches", "Gradle cache", true, nil),
                (".gradle/wrapper/dists", "Gradle downloads", true, nil),
                (".cocoapods/repos", "CocoaPods spec repos", false, "Re-downloads on the next pod install"),
                (".android/avd", "Android emulators", false, "Removes your Android virtual devices"),
            ]
            var out: [Candidate] = []
            for (p, n, sel, risk) in table {
                let u = home.appendingPathComponent(p)
                if exists(u) { out.append(Candidate(url: u, name: n, detail: "~/" + p, selected: sel, risk: risk)) }
            }
            for u in listOK(home.appendingPathComponent(".cache")) {
                let models = u.lastPathComponent.range(of: "huggingface|torch|lm-studio|ollama|whisper", options: [.regularExpression, .caseInsensitive]) != nil
                out.append(Candidate(url: u, name: "~/.cache/" + u.lastPathComponent, detail: "Tool cache", selected: !models,
                                     risk: models ? "Downloaded AI models: large to download again" : nil))
            }
            return out

        case .residue:
            let idx = installedApps(home: home, running: running)
            if idx.count < 5 { throw ScanError(message: "Couldn't list installed apps, so leftovers weren't checked.") }
            let roots = ["Application Support", "Containers", "Group Containers", "Preferences", "Saved Application State", "HTTPStorages", "WebKit", "LaunchAgents", "Cookies"]
            var out: [Candidate] = []
            for r in roots {
                for u in listOK(lib.appendingPathComponent(r)) {
                    let n = u.lastPathComponent
                    if n.hasPrefix(".") || isOwned(n, idx) || !olderThan(u, days: 60) { continue }
                    out.append(Candidate(url: u, name: n, detail: "No installed app matches · in \(r)", selected: false,
                                         risk: r == "LaunchAgents" ? "Background helper: check it isn't part of a tool you use" : nil))
                }
            }
            return out

        case .installers:
            let exts: Set<String> = ["dmg", "pkg", "mpkg", "xip", "iso"]
            return try list(home.appendingPathComponent("Downloads"))
                .filter { exts.contains($0.pathExtension.lowercased()) }
                .map { Candidate(url: $0, name: $0.lastPathComponent, detail: "Installer", selected: olderThan($0, days: 7), risk: nil) }

        case .large:
            let out = sh("/usr/bin/mdfind", ["-onlyin", home.path, "kMDItemFSSize > 524288000"])
            let skip = ["/Library/", ".photoslibrary", ".musiclibrary", ".tvlibrary", ".fcpbundle", ".app/", "/.Trash/", "/.", ".prproj", ".aep"]
            return out.split(separator: "\n").map(String.init).filter { (p: String) -> Bool in
                let rel = String(p.dropFirst(home.path.count))
                return p.hasPrefix(home.path) && !skip.contains(where: { rel.contains($0) })
            }.map { (p: String) -> Candidate in
                let u = URL(fileURLWithPath: p)
                return Candidate(url: u, name: u.lastPathComponent, detail: "~" + u.deletingLastPathComponent().path.dropFirst(home.path.count), selected: false, risk: nil)
            }

        case .ios:
            var out: [Candidate] = []
            let backups = lib.appendingPathComponent("Application Support/MobileSync/Backup")
            var backupError: Error?
            do {
                for u in try list(backups) {
                    out.append(Candidate(url: u, name: "Device backup " + String(u.lastPathComponent.prefix(8)), detail: "iPhone/iPad backup", selected: false,
                                         risk: "Your only copy if the device isn't backed up to iCloud"))
                }
            } catch { if exists(backups) { backupError = error } }
            for d in ["iTunes/iPhone Software Updates", "iTunes/iPad Software Updates"] {
                for u in listOK(lib.appendingPathComponent(d)) {
                    out.append(Candidate(url: u, name: u.lastPathComponent, detail: "iOS software update", selected: true, risk: nil))
                }
            }
            if let e = backupError, out.isEmpty { throw e }
            return out

        case .trash:
            return try list(home.appendingPathComponent(".Trash")).map {
                Candidate(url: $0, name: $0.lastPathComponent, detail: "In Trash · deleted permanently when cleaned", selected: true, risk: nil)
            }
        }
    }

    static func scan(_ c: CategoryID, home: URL, running: Set<String>, taken: Set<String>) -> ScanResult {
        do {
            let cands = try candidates(c, home: home, running: running).filter { !taken.contains($0.url.path) }
            // Measure sizes in parallel across CPU cores.
            final class Box { var sizes: [Int64?]; init(_ n: Int) { sizes = Array(repeating: nil, count: n) } }
            let box = Box(cands.count)
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: cands.count) { i in
                let s = size(of: cands[i].url)
                lock.lock(); box.sizes[i] = s; lock.unlock()
            }
            var items: [CleanItem] = []
            var blocked = 0
            for (i, cd) in cands.enumerated() {
                guard let s = box.sizes[i] else { blocked += 1; continue }
                if s <= 0 { continue }
                items.append(CleanItem(url: cd.url, name: cd.name, detail: cd.detail, size: s, modified: modified(cd.url),
                                       selected: cd.selected, risk: cd.risk, category: c))
            }
            items.sort { $0.size > $1.size }
            return ScanResult(items: items, blocked: blocked, error: nil)
        } catch {
            return ScanResult(items: [], blocked: 0, error: error.localizedDescription)
        }
    }
}


// MARK: - File kinds & chart slices

enum FileKind: String, CaseIterable, Sendable {
    case folder = "Folders"
    case video = "Videos"
    case image = "Images"
    case audio = "Audio"
    case document = "Documents"
    case archive = "Archives & Disk Images"
    case code = "Code & Projects"
    case app = "Apps"
    case other = "Other"

    var symbol: String {
        switch self {
        case .folder: return "folder"
        case .video: return "film"
        case .image: return "photo"
        case .audio: return "music.note"
        case .document: return "doc.text"
        case .archive: return "archivebox"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .app: return "app"
        case .other: return "doc"
        }
    }

    static func of(_ ext: String, path: String) -> FileKind {
        if ext.lowercased() == "app" || path.contains(".app/") { return .app }
        if path.contains(".photoslibrary/") { return .image }
        if path.contains(".fcpbundle/") { return .video }
        if path.contains("/node_modules/") || path.contains("/.git/") || path.contains("/DerivedData/") { return .code }
        switch ext.lowercased() {
        case "mov", "mp4", "m4v", "avi", "mkv", "mts", "braw", "r3d", "mxf", "webm", "prproj", "aep", "drp":
            return .video
        case "jpg", "jpeg", "png", "heic", "gif", "tiff", "tif", "raw", "cr2", "cr3", "nef", "arw", "dng", "psd", "ai", "svg", "webp", "bmp":
            return .image
        case "mp3", "wav", "aac", "m4a", "flac", "aiff", "aif", "ogg", "caf":
            return .audio
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "txt", "rtf", "md", "csv", "epub":
            return .document
        case "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "dmg", "iso", "pkg", "xip":
            return .archive
        case "swift", "js", "ts", "tsx", "jsx", "py", "java", "kt", "c", "cpp", "h", "m", "go", "rs", "rb", "php", "html", "css", "json", "xml", "yml", "yaml", "sql", "sh", "dart", "gradle", "lock", "map":
            return .code
        default:
            return .other
        }
    }
}

struct Slice: Identifiable {
    let id: String
    let label: String
    let bytes: Int64
    let rank: Int
    var opacity: Double?

    init(label: String, bytes: Int64, rank: Int, opacity: Double? = nil) {
        self.id = label
        self.label = label
        self.bytes = bytes
        self.rank = rank
        self.opacity = opacity
    }

    static func top(_ d: [String: Int64], limit: Int) -> [Slice] {
        let sorted = d.filter { $0.value > 0 }.sorted { $0.value > $1.value }
        var out: [Slice] = []
        for (i, kv) in sorted.prefix(limit).enumerated() {
            out.append(Slice(label: kv.key, bytes: kv.value, rank: i))
        }
        let rest = sorted.dropFirst(limit).reduce(Int64(0)) { $0 + $1.value }
        if rest > 0 { out.append(Slice(label: "Everything else", bytes: rest, rank: out.count)) }
        return out
    }
}

/// Monochrome palette: rank 0 is darkest (black in light mode, white in dark mode).
func shade(_ s: Slice, _ count: Int) -> Color {
    if let o = s.opacity {
        if o < 0.2 { return Color.primary.opacity(0.12) }          // free space
        return s.rank == 0 ? Theme.amber : Theme.accent            // junk / used
    }
    if s.label == "Everything else" { return Color.primary.opacity(0.25) }
    return Theme.palette[s.rank % Theme.palette.count]
}

struct FileRef: Identifiable, Sendable, Hashable {
    var id: String { path }
    let path: String
    let size: Int64
    let modified: Date?
    var url: URL { URL(fileURLWithPath: path) }
    var name: String { (path as NSString).lastPathComponent }
}

// MARK: - Analytics engine (walks a folder or drive once)

struct WalkResult: Sendable {
    var folders: [String: Int64] = [:]
    var kinds: [String: Int64] = [:]
    var kindCounts: [String: Int] = [:]
    var ages: [Int: Int64] = [:]
    var biggest: [FileRef] = []
    var files = 0
    var total: Int64 = 0
}

enum Analyzer {
    static let ageBuckets = ["Last 30 days", "1–6 months", "6–12 months", "1–3 years", "Over 3 years", "Unknown"]

    static func ageIndex(_ d: Date?) -> Int {
        guard let d = d else { return 5 }
        let days = -d.timeIntervalSinceNow / 86_400
        if days < 30 { return 0 }
        if days < 182 { return 1 }
        if days < 365 { return 2 }
        if days < 1_095 { return 3 }
        return 4
    }

    static func walk(root: URL, skipSystem: Bool, progress: @escaping @Sendable (Int) -> Void) -> WalkResult {
        var r = WalkResult()
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey]
        let keySet = Set(keys)
        let rootPath = root.path == "/" ? "" : root.path
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else { return r }
        let skipPrefixes = ["/System", "/private", "/Volumes", "/dev", "/cores", "/Library/Developer/CoreSimulator/Volumes"]
        let badForBiggest = [".app/", ".photoslibrary/", ".fcpbundle/", "/System/", ".musiclibrary/"]
        for case let u as URL in e {
            let p = u.path
            if skipSystem && skipPrefixes.contains(where: { p.hasPrefix($0) }) {
                e.skipDescendants()
                continue
            }
            guard let v = try? u.resourceValues(forKeys: keySet), v.isRegularFile == true else { continue }
            let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            r.files += 1
            r.total += size
            let rel = p.count > rootPath.count + 1 ? String(p.dropFirst(rootPath.count + 1)) : u.lastPathComponent
            let top: String
            if let slash = rel.firstIndex(of: "/") { top = String(rel[..<slash]) } else { top = "Files at top level" }
            r.folders[top, default: 0] += size
            let kind = FileKind.of(u.pathExtension, path: p).rawValue
            r.kinds[kind, default: 0] += size
            r.kindCounts[kind, default: 0] += 1
            r.ages[ageIndex(v.contentModificationDate), default: 0] += size
            if size >= 50_000_000 && !badForBiggest.contains(where: { p.contains($0) }) {
                r.biggest.append(FileRef(path: p, size: size, modified: v.contentModificationDate))
                if r.biggest.count > 80 {
                    r.biggest.sort { $0.size > $1.size }
                    r.biggest.removeLast(r.biggest.count - 40)
                }
            }
            if r.files % 5_000 == 0 { progress(r.files) }
        }
        r.biggest.sort { $0.size > $1.size }
        if r.biggest.count > 40 { r.biggest.removeLast(r.biggest.count - 40) }
        return r
    }
}

@MainActor
final class AnalysisModel: ObservableObject {
    let root: URL
    let skipSystem: Bool
    @Published var running = false
    @Published var filesSeen = 0
    @Published var result: WalkResult?
    @Published var finishedAt: Date?

    init(root: URL, skipSystem: Bool) {
        self.root = root
        self.skipSystem = skipSystem
    }

    func run() async {
        guard !running else { return }
        running = true
        filesSeen = 0
        let root = self.root
        let skip = self.skipSystem
        let r = await Task.detached(priority: .userInitiated) { () -> WalkResult in
            Analyzer.walk(root: root, skipSystem: skip) { n in
                Task { @MainActor [weak self] in self?.filesSeen = n }
            }
        }.value
        result = r
        running = false
        finishedAt = Date()
    }

    var kindSlices: [Slice] { Slice.top(result?.kinds ?? [:], limit: 8) }
    var folderSlices: [Slice] { Slice.top(result?.folders ?? [:], limit: 10) }
    var ageSlices: [Slice] {
        guard let r = result else { return [] }
        var out: [Slice] = []
        for (i, label) in Analyzer.ageBuckets.enumerated() {
            let b = r.ages[i] ?? 0
            if b > 0 || i < 5 { out.append(Slice(label: label, bytes: b, rank: i)) }
        }
        return out
    }

    func removedFiles(_ urls: [URL]) {
        guard var r = result else { return }
        let gone = Set(urls.map { $0.path })
        let freed = r.biggest.filter { gone.contains($0.path) }.reduce(Int64(0)) { $0 + $1.size }
        r.biggest.removeAll { gone.contains($0.path) }
        r.total -= freed
        result = r
    }
}

// MARK: - Devices (mounted volumes) and the Finder-style browser

struct VolumeInfo: Identifiable, Hashable {
    let url: URL
    let name: String
    let total: Int64
    let free: Int64
    let isInternal: Bool
    let isRemovable: Bool
    let isEjectable: Bool
    let isNetwork: Bool
    let format: String
    let isRoot: Bool

    var id: String { url.path }
    var used: Int64 { max(0, total - free) }
    /// External disks, USB sticks, SD cards, disk images and network shares can be ejected. This Mac's own disk can't.
    var canEject: Bool {
        if isRoot { return false }
        // Many USB/Thunderbolt hard drives and SSDs report "not ejectable", so also accept anything mounted under /Volumes.
        return isEjectable || isRemovable || isNetwork || !isInternal || url.path.hasPrefix("/Volumes/")
    }
    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    var symbol: String {
        if isNetwork { return "server.rack" }
        if isRoot || (isInternal && !isEjectable) { return "internaldrive" }
        return "externaldrive"
    }

    var kindLabel: String {
        if isRoot { return "This Mac" }
        if isNetwork { return "Network" }
        if canEject { return "External" }
        return "Internal"
    }

    static func load() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                      .volumeAvailableCapacityForImportantUsageKey, .volumeIsInternalKey, .volumeIsRemovableKey,
                                      .volumeIsEjectableKey, .volumeIsLocalKey, .volumeLocalizedFormatDescriptionKey, .volumeIsRootFileSystemKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        var out: [VolumeInfo] = []
        for u in urls {
            if u.path.hasPrefix("/System/Volumes") { continue }
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
            let total = Int64(v.volumeTotalCapacity ?? 0)
            if total <= 0 { continue }
            var free = Int64(v.volumeAvailableCapacity ?? 0)
            if let imp = v.volumeAvailableCapacityForImportantUsage, imp > 0 { free = imp }
            let isRoot = v.volumeIsRootFileSystem ?? (u.path == "/")
            out.append(VolumeInfo(url: u, name: v.volumeLocalizedName ?? u.lastPathComponent, total: total, free: free,
                                  isInternal: v.volumeIsInternal ?? false, isRemovable: v.volumeIsRemovable ?? false,
                                  isEjectable: v.volumeIsEjectable ?? false, isNetwork: !(v.volumeIsLocal ?? true),
                                  format: v.volumeLocalizedFormatDescription ?? "", isRoot: isRoot))
        }
        return out.sorted { a, b in
            if a.isRoot != b.isRoot { return a.isRoot }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

struct FSEntry: Identifiable {
    var id: String { url.path }
    let url: URL
    let name: String
    let isDir: Bool
    let isPackage: Bool
    let isHidden: Bool
    var size: Int64?
    let modified: Date?
    let kind: FileKind
}

enum SortMode: String, CaseIterable, Identifiable {
    case size, name, date
    var id: String { rawValue }
    var title: String {
        switch self {
        case .size: return "Size"
        case .name: return "Name"
        case .date: return "Date Modified"
        }
    }
}

enum DeviceTab: Hashable { case files, analytics }

@MainActor
final class BrowserModel: ObservableObject {
    let root: URL
    @Published var path: URL
    @Published var entries: [FSEntry] = []
    @Published var error: String?
    @Published var sizing = false
    @Published var showHidden = false
    @Published var sort: SortMode = .size
    @Published var checked: Set<String> = []
    @Published var tab: DeviceTab = .files
    private var task: Task<Void, Never>?
    private var cache: [String: Int64] = [:]

    init(root: URL, start: URL) {
        self.root = root
        self.path = start
        load()
    }

    func visible(_ query: String) -> [FSEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let e = entries.filter { (showHidden || !$0.isHidden) && (q.isEmpty || $0.name.lowercased().contains(q)) }
        switch sort {
        case .size: return e.sorted { ($0.size ?? -1) > ($1.size ?? -1) }
        case .name: return e.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .date: return e.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        }
    }

    var canGoUp: Bool { path.path != root.path && path.path != "/" }

    var crumbs: [URL] {
        var out: [URL] = []
        var u = path
        for _ in 0..<40 {
            out.insert(u, at: 0)
            if u.path == root.path || u.path == "/" { break }
            let parent = u.deletingLastPathComponent()
            if parent.path == u.path { break }
            u = parent
        }
        return out
    }

    func load() {
        task?.cancel()
        checked = []
        error = nil
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isHiddenKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey]
        let keySet = Set(keys)
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: path, includingPropertiesForKeys: keys, options: [])
            entries = urls.compactMap { (u: URL) -> FSEntry? in
                guard let v = try? u.resourceValues(forKeys: keySet) else { return nil }
                let dir = v.isDirectory ?? false
                let pkg = v.isPackage ?? false
                let size: Int64? = dir ? cache[u.path] : Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
                let kind: FileKind = (dir && !pkg) ? .folder : FileKind.of(u.pathExtension, path: u.path)
                return FSEntry(url: u, name: u.lastPathComponent, isDir: dir, isPackage: pkg,
                               isHidden: (v.isHidden ?? false) || u.lastPathComponent.hasPrefix("."),
                               size: size, modified: v.contentModificationDate, kind: kind)
            }
        } catch {
            entries = []
            self.error = error.localizedDescription
        }
        calculateSizes()
    }

    func calculateSizes() {
        let dirs = entries.filter { $0.isDir && $0.size == nil }.map { $0.url }
        guard !dirs.isEmpty else { sizing = false; return }
        sizing = true
        task = Task { [weak self] in
            await withTaskGroup(of: (String, Int64?).self) { group in
                for u in dirs {
                    group.addTask { (u.path, Scanner.size(of: u)) }
                }
                for await (p, s) in group {
                    if Task.isCancelled { group.cancelAll(); break }
                    guard let self = self else { continue }
                    if let s = s { self.cache[p] = s }
                    if let i = self.entries.firstIndex(where: { $0.id == p }) {
                        self.entries[i].size = s ?? 0
                    }
                }
            }
            if !Task.isCancelled { self?.sizing = false }
        }
    }

    /// Stops folder sizing so Sweep isn't holding files open on a drive that is being ejected.
    func cancel() {
        task?.cancel()
        task = nil
        sizing = false
    }

    func open(_ e: FSEntry) {
        if e.isDir && !e.isPackage { go(e.url) } else { NSWorkspace.shared.open(e.url) }
    }

    func go(_ u: URL) {
        path = u
        load()
    }

    func up() {
        guard canGoUp else { return }
        go(path.deletingLastPathComponent())
    }

    func toggle(_ id: String) {
        if checked.contains(id) { checked.remove(id) } else { checked.insert(id) }
    }

    func removed(_ urls: [URL]) {
        let gone = Set(urls.map { $0.path })
        entries.removeAll { gone.contains($0.id) }
        checked.subtract(gone)
        cache = cache.filter { entry in !gone.contains(where: { $0 == entry.key || $0.hasPrefix(entry.key + "/") || entry.key.hasPrefix($0 + "/") }) }
    }
}

@MainActor
final class DeviceStore: ObservableObject {
    @Published var volumes: [VolumeInfo] = []
    @Published var message: String?
    /// Drives ticked for "Eject Selected".
    @Published var ejectSelection: Set<String> = []
    /// Drives being ejected right now.
    @Published var ejecting: Set<String> = []
    /// Volumes on connected disks that are not mounted (can be mounted again).
    @Published var unmounted: [UnmountedVolume] = []
    @Published var mounting: Set<String> = []
    private var listingUnmounted = false
    private var browsers: [String: BrowserModel] = [:]
    private var analyses: [String: AnalysisModel] = [:]
    private var observers: [NSObjectProtocol] = []

    init() {
        refresh()
        // Watch for drives here (not in the window) so the menu bar stays up to date even when the window is closed.
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
    }

    func refresh() {
        let v = VolumeInfo.load()
        if v != volumes { volumes = v }
        let ids = Set(v.map { $0.id })
        browsers = browsers.filter { ids.contains($0.key) }
        analyses = analyses.filter { ids.contains($0.key) }
        let ejectable = Set(v.filter { $0.canEject }.map { $0.id })
        if !ejectSelection.isSubset(of: ejectable) { ejectSelection.formIntersection(ejectable) }
        refreshUnmounted()
    }

    var ejectableVolumes: [VolumeInfo] { volumes.filter { $0.canEject } }
    var selectedForEject: [VolumeInfo] { ejectableVolumes.filter { ejectSelection.contains($0.id) } }
    var isEjecting: Bool { !ejecting.isEmpty }

    func isSelected(_ v: VolumeInfo) -> Bool { ejectSelection.contains(v.id) }

    func setSelected(_ v: VolumeInfo, _ on: Bool) {
        guard v.canEject else { return }
        if on { ejectSelection.insert(v.id) } else { ejectSelection.remove(v.id) }
    }

    var allSelected: Bool { !ejectableVolumes.isEmpty && ejectableVolumes.allSatisfy { ejectSelection.contains($0.id) } }

    func selectAll(_ on: Bool) {
        ejectSelection = on ? Set(ejectableVolumes.map { $0.id }) : []
    }

    var rootVolume: VolumeInfo? { volumes.first { $0.isRoot } }

    func browser(for v: VolumeInfo) -> BrowserModel {
        if let b = browsers[v.id] { return b }
        let start = v.isRoot ? FileManager.default.homeDirectoryForCurrentUser : v.url
        let b = BrowserModel(root: v.url, start: start)
        browsers[v.id] = b
        return b
    }

    func analysis(for v: VolumeInfo) -> AnalysisModel {
        if let a = analyses[v.id] { return a }
        let a = AnalysisModel(root: v.url, skipSystem: v.isRoot)
        analyses[v.id] = a
        return a
    }

    func eject(_ v: VolumeInfo) { run(.eject, [v]) }
    func ejectSelected() { run(.eject, selectedForEject) }
    func ejectAll() { run(.eject, ejectableVolumes) }
    func unmount(_ v: VolumeInfo) { run(.unmount, [v]) }
    func unmountSelected() { run(.unmount, selectedForEject) }
    func unmountAll() { run(.unmount, ejectableVolumes) }
    func eject(_ list: [VolumeInfo]) { run(.eject, list) }

    /// Safely ejects or unmounts drives one after another, the same way Finder does: macOS flushes pending
    /// writes first and refuses (never forces) if a file or app is still using the drive, so no data is lost.
    /// Eject: the whole disk goes away and can be unplugged. Unmount: only the volume goes away; the disk stays
    /// connected and can be mounted again from Sweep without unplugging it.
    func run(_ action: DriveAction, _ list: [VolumeInfo]) {
        let todo = list.filter { $0.canEject && !ejecting.contains($0.id) }
        guard !todo.isEmpty else { return }
        for v in todo {
            browsers[v.id]?.cancel()   // let go of any folders Sweep itself has open on the drive
            ejecting.insert(v.id)
        }
        let verb = action == .eject ? "Ejecting" : "Unmounting"
        message = todo.count == 1 ? "\(verb) \(todo[0].name)…" : "\(verb) \(todo.count) drives…"
        let items = todo.map { (id: $0.id, name: $0.name, url: $0.url) }
        Task {
            var done: [String] = []
            var failed: [String] = []
            for item in items {
                let url = item.url
                let err: String? = await Task.detached(priority: .userInitiated) { () -> String? in
                    // Another volume on the same disk may already have gone along with this one.
                    let mounted = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: []) ?? []).map { $0.standardizedFileURL.path }
                    if !mounted.contains(url.standardizedFileURL.path) { return nil }
                    switch action {
                    case .eject:
                        do {
                            try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                            return nil
                        } catch {
                            return error.localizedDescription
                        }
                    case .unmount:
                        let r = DiskUtil.run(["unmount", url.path])
                        return r.ok ? nil : r.output
                    }
                }.value
                ejecting.remove(item.id)
                if let err = err {
                    failed.append("\(item.name) (\(err))")
                } else {
                    done.append(item.name)
                    ejectSelection.remove(item.id)
                }
            }
            refresh()
            var parts: [String] = []
            if !done.isEmpty {
                let names = ListFormatter.localizedString(byJoining: done)
                if action == .eject {
                    parts.append("\(names) ejected safely. You can unplug \(done.count == 1 ? "it" : "them") now.")
                } else {
                    parts.append("\(names) unmounted safely. \(done.count == 1 ? "It stays" : "They stay") connected: press Mount to bring \(done.count == 1 ? "it" : "them") back.")
                }
            }
            if !failed.isEmpty {
                parts.append("Couldn't \(action == .eject ? "eject" : "unmount") \(failed.joined(separator: ", ")). A file or app is still using it. Close it and try again.")
            }
            message = parts.joined(separator: " ")
        }
    }

    // MARK: Mounting

    func refreshUnmounted() {
        guard !listingUnmounted else { return }
        listingUnmounted = true
        Task {
            let list = await Task.detached(priority: .utility) { DiskUtil.unmountedVolumes() }.value
            listingUnmounted = false
            if list != unmounted {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { unmounted = list }
            }
        }
    }

    func mount(_ u: UnmountedVolume) { mount([u]) }
    func mountAll() { mount(unmounted) }

    func mount(_ list: [UnmountedVolume]) {
        let todo = list.filter { !mounting.contains($0.id) }
        guard !todo.isEmpty else { return }
        for u in todo { mounting.insert(u.id) }
        message = todo.count == 1 ? "Mounting \(todo[0].name)…" : "Mounting \(todo.count) drives…"
        Task {
            var done: [String] = []
            var failed: [String] = []
            for u in todo {
                let id = u.id
                let r = await Task.detached(priority: .userInitiated) { DiskUtil.run(["mount", id]) }.value
                mounting.remove(u.id)
                if r.ok { done.append(u.name) } else { failed.append("\(u.name) (\(r.output))") }
            }
            refresh()
            var parts: [String] = []
            if !done.isEmpty { parts.append("\(ListFormatter.localizedString(byJoining: done)) mounted and ready.") }
            if !failed.isEmpty { parts.append("Couldn't mount \(failed.joined(separator: ", ")).") }
            message = parts.joined(separator: " ")
        }
    }
}

enum DriveAction: Sendable { case eject, unmount }

/// A volume on a connected disk that isn't mounted right now (for example after Unmount).
struct UnmountedVolume: Identifiable, Hashable, Sendable {
    let id: String        // BSD identifier, e.g. disk4s2
    let name: String
    let size: Int64
    let content: String
}

/// Thin wrapper around Apple's `diskutil`. Only uses its normal (non-forced) mount and unmount.
enum DiskUtil {
    static func runData(_ args: [String]) -> (status: Int32, data: Data) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, Data(error.localizedDescription.utf8)) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, data)
    }

    static func run(_ args: [String]) -> (ok: Bool, output: String) {
        let r = runData(args)
        let text = String(data: r.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (r.status == 0, text)
    }

    /// Volumes on external disks that are connected but not mounted.
    static func unmountedVolumes() -> [UnmountedVolume] {
        let r = runData(["list", "-plist", "external"])
        guard r.status == 0,
              let plist = try? PropertyListSerialization.propertyList(from: r.data, format: nil) as? [String: Any],
              let disks = plist["AllDisksAndPartitions"] as? [[String: Any]] else { return [] }
        let skipContent: Set<String> = ["EFI", "Apple_Boot", "Apple_APFS", "Apple_APFS_ISC", "Apple_APFS_Recovery",
                                        "Microsoft Reserved", "Apple_partition_map", "Apple_Free", "Apple_Driver43",
                                        "Apple_Driver_ATAPI", "Apple_Patches"]
        let skipNames: Set<String> = ["Preboot", "Recovery", "VM", "Update", "EFI"]
        var out: [UnmountedVolume] = []
        var seen = Set<String>()
        func consider(_ d: [String: Any]) {
            guard let id = d["DeviceIdentifier"] as? String, !seen.contains(id) else { return }
            if let mp = d["MountPoint"] as? String, !mp.isEmpty { return }
            let content = d["Content"] as? String ?? ""
            let name = d["VolumeName"] as? String ?? ""
            if skipContent.contains(content) || skipNames.contains(name) { return }
            if (d["OSInternal"] as? Bool) == true { return }
            if name.isEmpty && content.isEmpty { return }
            let size = (d["Size"] as? NSNumber)?.int64Value ?? 0
            if size > 0 && size < 50_000_000 { return }
            seen.insert(id)
            out.append(UnmountedVolume(id: id, name: name.isEmpty ? id : name, size: size, content: content))
        }
        for disk in disks {
            let parts = disk["Partitions"] as? [[String: Any]] ?? []
            let apfs = disk["APFSVolumes"] as? [[String: Any]] ?? []
            parts.forEach(consider)
            apfs.forEach(consider)
            if parts.isEmpty && apfs.isEmpty { consider(disk) }   // whole-disk volumes (some USB sticks)
        }
        return out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

// MARK: - Duplicate finder

struct DupGroup: Identifiable, Sendable {
    let id: String
    let size: Int64
    var files: [FileRef]
    var wasted: Int64 { size * Int64(max(files.count - 1, 0)) }
}

enum Duplicates {
    static func find(in root: URL, minSize: Int64, progress: @escaping @Sendable (String) -> Void) -> [DupGroup] {
        var bySize: [Int64: [FileRef]] = [:]
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let keySet = Set(keys)
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                     options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                     errorHandler: { _, _ in true }) else { return [] }
        var n = 0
        for case let u as URL in e {
            guard let v = try? u.resourceValues(forKeys: keySet), v.isRegularFile == true, let s = v.fileSize else { continue }
            let size = Int64(s)
            if size < minSize { continue }
            bySize[size, default: []].append(FileRef(path: u.path, size: size, modified: v.contentModificationDate))
            n += 1
            if n % 500 == 0 { progress("Listing files… \(n) found") }
        }
        let candidates = bySize.filter { $0.value.count > 1 }
        var groups: [DupGroup] = []
        var done = 0
        for (size, files) in candidates {
            var byQuick: [String: [FileRef]] = [:]
            for f in files {
                if let h = hash(f.path, limit: 65_536) { byQuick[h, default: []].append(f) }
            }
            for (_, quick) in byQuick where quick.count > 1 {
                var byFull: [String: [FileRef]] = [:]
                for f in quick {
                    if let h = hash(f.path, limit: nil) { byFull[h, default: []].append(f) }
                }
                for (h, same) in byFull where same.count > 1 {
                    let sorted = same.sorted { ($0.modified ?? .distantPast) < ($1.modified ?? .distantPast) }
                    groups.append(DupGroup(id: h, size: size, files: sorted))
                }
            }
            done += 1
            progress("Comparing contents… \(done) of \(candidates.count)")
        }
        return groups.sorted { $0.wasted > $1.wasted }
    }

    static func hash(_ path: String, limit: Int?) -> String? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        var read = 0
        while true {
            var want = 1 << 20
            if let limit = limit { want = min(want, limit - read) }
            if want <= 0 { break }
            let data = h.readData(ofLength: want)
            if data.isEmpty { break }
            hasher.update(data: data)
            read += data.count
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
final class DuplicatesModel: ObservableObject {
    @Published var folder: URL?
    @Published var running = false
    @Published var phase = ""
    @Published var groups: [DupGroup] = []
    @Published var checked: Set<String> = []
    @Published var minMB: Double = 1

    func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.prompt = "Find Duplicates"
        p.message = "Choose a folder or drive to search for identical files"
        if p.runModal() == .OK, let u = p.url {
            folder = u
            Task { await scan() }
        }
    }

    func scan() async {
        guard let root = folder, !running else { return }
        running = true
        groups = []
        checked = []
        phase = "Listing files…"
        let minSize = Int64(minMB * 1_000_000)
        let found = await Task.detached(priority: .userInitiated) { () -> [DupGroup] in
            Duplicates.find(in: root, minSize: minSize) { msg in
                Task { @MainActor [weak self] in self?.phase = msg }
            }
        }.value
        groups = found
        // Keep the oldest copy in every set; tick the rest.
        for g in found { for f in g.files.dropFirst() { checked.insert(f.path) } }
        running = false
        phase = found.isEmpty ? "No duplicates found." : "\(found.count) sets of identical files"
    }

    var wasted: Int64 { groups.reduce(0) { $0 + $1.wasted } }
    var checkedFiles: [FileRef] { groups.flatMap { $0.files }.filter { checked.contains($0.path) } }
    var checkedBytes: Int64 { checkedFiles.reduce(0) { $0 + $1.size } }

    /// Never lets every copy in a set be ticked.
    func toggle(_ f: FileRef, in g: DupGroup) {
        if checked.contains(f.path) {
            checked.remove(f.path)
        } else {
            let others = g.files.filter { $0.path != f.path }
            if others.allSatisfy({ checked.contains($0.path) }) {
                phase = "At least one copy in each set is always kept."
                return
            }
            checked.insert(f.path)
        }
    }

    func removed(_ urls: [URL]) {
        let gone = Set(urls.map { $0.path })
        checked.subtract(gone)
        groups = groups.compactMap { g -> DupGroup? in
            var g2 = g
            g2.files.removeAll { gone.contains($0.path) }
            return g2.files.count > 1 ? g2 : nil
        }
    }

    var chartSlices: [Slice] {
        var d: [String: Int64] = [:]
        for g in groups { d[g.files.first?.name ?? g.id, default: 0] += g.wasted }
        return Slice.top(d, limit: 8)
    }
}

// MARK: - Apps & uninstaller

struct AppEntry: Identifiable, Sendable {
    var id: String { url.path }
    let url: URL
    let name: String
    let bundleID: String?
    let version: String?
    let size: Int64
    let lastUsed: Date?
    var isApple: Bool { bundleID?.hasPrefix("com.apple.") ?? false }
}

enum AppScanner {
    static func scan(home: URL) -> [AppEntry] {
        var urls: [URL] = []
        for d in ["/Applications", home.appendingPathComponent("Applications").path] {
            for u in Scanner.listOK(URL(fileURLWithPath: d)) {
                if u.pathExtension == "app" {
                    urls.append(u)
                } else if u.pathExtension.isEmpty, u.lastPathComponent != "Utilities" {
                    urls += Scanner.listOK(u).filter { $0.pathExtension == "app" }
                }
            }
        }
        final class Box { var sizes: [Int64]; init(_ n: Int) { sizes = Array(repeating: 0, count: n) } }
        let box = Box(urls.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: urls.count) { i in
            let s = Scanner.size(of: urls[i]) ?? 0
            lock.lock(); box.sizes[i] = s; lock.unlock()
        }
        var out: [AppEntry] = []
        for (i, u) in urls.enumerated() {
            let b = Bundle(url: u)
            let display = (b?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (b?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? u.deletingPathExtension().lastPathComponent
            let version = b?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            let used = try? u.resourceValues(forKeys: [.contentAccessDateKey]).contentAccessDate
            out.append(AppEntry(url: u, name: display, bundleID: b?.bundleIdentifier, version: version, size: box.sizes[i], lastUsed: used))
        }
        return out.sorted { $0.size > $1.size }
    }

    /// Support files an app leaves in ~/Library, found by bundle ID and name.
    static func leftovers(bundleID: String?, name: String, home: URL) -> [URL] {
        let lib = home.appendingPathComponent("Library")
        var c: [String] = []
        if let id = bundleID {
            c += ["Application Support/\(id)", "Caches/\(id)", "Preferences/\(id).plist", "Containers/\(id)",
                  "Saved Application State/\(id).savedState", "HTTPStorages/\(id)", "HTTPStorages/\(id).binarycookies",
                  "WebKit/\(id)", "Cookies/\(id).binarycookies", "Logs/\(id)", "LaunchAgents/\(id).plist"]
        }
        if name.count >= 3 {
            c += ["Application Support/\(name)", "Logs/\(name)", "Caches/\(name)"]
        }
        var seen = Set<String>()
        return c.map { lib.appendingPathComponent($0) }.filter { u in
            guard FileManager.default.fileExists(atPath: u.path), !seen.contains(u.path) else { return false }
            seen.insert(u.path)
            return true
        }
    }
}

@MainActor
final class AppsModel: ObservableObject {
    @Published var apps: [AppEntry] = []
    @Published var running = false
    @Published var preparing = false
    @Published var checked: Set<String> = []

    func scan() async {
        guard !running else { return }
        running = true
        let home = FileManager.default.homeDirectoryForCurrentUser
        apps = await Task.detached(priority: .userInitiated) { () -> [AppEntry] in AppScanner.scan(home: home) }.value
        checked = checked.filter { p in apps.contains { $0.id == p } }
        running = false
    }

    var total: Int64 { apps.reduce(0) { $0 + $1.size } }
    var chartSlices: [Slice] {
        var d: [String: Int64] = [:]
        for a in apps { d[a.name, default: 0] += a.size }
        return Slice.top(d, limit: 10)
    }

    func toggle(_ id: String) {
        if checked.contains(id) { checked.remove(id) } else { checked.insert(id) }
    }

    func uninstall(_ selected: [AppEntry], nav: NavStore) async {
        guard !selected.isEmpty else { return }
        preparing = true
        let home = FileManager.default.homeDirectoryForCurrentUser
        let items = await Task.detached(priority: .userInitiated) { () -> [TrashItem] in
            var out: [TrashItem] = []
            for a in selected {
                out.append(TrashItem(url: a.url, name: a.name, size: a.size, forcePermanent: false, note: "App"))
                for l in AppScanner.leftovers(bundleID: a.bundleID, name: a.name, home: home) {
                    out.append(TrashItem(url: l, name: l.lastPathComponent, size: Scanner.size(of: l) ?? 0,
                                         forcePermanent: false, note: "Leftover of \(a.name)"))
                }
            }
            return out
        }.value
        preparing = false
        let title = selected.count == 1 ? "Uninstall \(selected[0].name)?" : "Uninstall \(selected.count) apps?"
        nav.ask(title, items) { [weak self] urls in self?.removed(urls) }
    }

    func removed(_ urls: [URL]) {
        let gone = Set(urls.map { $0.path })
        apps.removeAll { gone.contains($0.id) }
        checked.subtract(gone)
    }
}

// MARK: - Shared "move to Trash" flow

struct TrashItem: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    let name: String
    let size: Int64
    let forcePermanent: Bool
    let note: String?
}

struct TrashRequest: Identifiable {
    let id = UUID()
    let title: String
    let items: [TrashItem]
    let onDone: @MainActor ([URL]) -> Void
}

enum Page: Hashable {
    case overview
    case device(String)
    case cleanup(CategoryID)
    case duplicates
    case apps
}

@MainActor
final class NavStore: ObservableObject {
    @Published var page: Page? = .overview
    @Published var query = ""
    @Published var request: TrashRequest?
    @Published var permanent = false
    @Published var working = false
    @Published var progress = 0.0
    @Published var label = ""
    @Published var result: CleanResult?

    func ask(_ title: String, _ items: [TrashItem], onDone: @escaping @MainActor ([URL]) -> Void) {
        guard !items.isEmpty, !working else { return }
        permanent = false
        result = nil
        request = TrashRequest(title: title, items: items, onDone: onDone)
    }

    func run() async {
        guard let req = request, !working else { return }
        working = true
        progress = 0
        var removed: [URL] = []
        var freed: Int64 = 0
        var trashed: Int64 = 0
        var failures: [String] = []
        let perm0 = permanent
        for (i, it) in req.items.enumerated() {
            let perm = perm0 || it.forcePermanent
            label = (perm ? "Deleting " : "Moving to Trash: ") + it.name
            let url = it.url
            let err = await Task.detached(priority: .userInitiated) { () -> String? in
                do {
                    if perm {
                        try FileManager.default.removeItem(at: url)
                    } else {
                        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                    }
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }.value
            if let err = err {
                failures.append("\(it.name): \(err)")
            } else {
                removed.append(url)
                if perm { freed += it.size } else { trashed += it.size }
            }
            progress = Double(i + 1) / Double(req.items.count)
        }
        working = false
        req.onDone(removed)
        result = CleanResult(count: removed.count, freed: freed, trashed: trashed, failures: failures)
    }

    func close() {
        guard !working else { return }
        request = nil
        result = nil
    }
}

// MARK: - Cleanup store (junk categories)

@MainActor
final class CleanupStore: ObservableObject {
    @Published var items: [CleanItem] = []
    @Published var states: [CategoryID: ScanState] = [:]
    @Published var notes: [CategoryID: String] = [:]
    @Published var isScanning = false
    @Published var hasScanned = false
    @Published var needsFDA = false
    @Published var stopRequested = false
    @Published var status = "Ready to scan"
    @Published var showSmall = false

    static let smallLimit: Int64 = 1_000_000

    func items(in c: CategoryID) -> [CleanItem] { items.filter { $0.category == c } }
    var selectedItems: [CleanItem] { items.filter { $0.selected } }
    func total(_ a: [CleanItem]) -> Int64 { a.reduce(0) { $0 + $1.size } }
    func state(_ c: CategoryID) -> ScanState { states[c] ?? .idle }

    func visibleItems(_ c: CategoryID, _ q: String) -> [CleanItem] {
        items.filter { $0.category == c && $0.matches(q) && (showSmall || $0.size >= CleanupStore.smallLimit || c == .residue || c == .trash) }
    }

    func subtitle(_ c: CategoryID) -> String {
        switch state(c) {
        case .idle: return "Not scanned"
        case .scanning: return "Scanning…"
        case .failed: return "Needs Full Disk Access"
        case .done:
            let all = items(in: c)
            if all.isEmpty { return "Nothing to clean" }
            let sel = all.filter { $0.selected }
            return "\(all.count) items · \(fmt(total(sel))) selected"
        }
    }

    func toggle(_ id: UUID) {
        if let i = items.firstIndex(where: { $0.id == id }) { items[i].selected.toggle() }
        updateBadge()
    }

    func toggleAll(_ c: CategoryID) {
        let value = !items(in: c).allSatisfy { $0.selected }
        setAll(c, value, "")
    }

    func setAll(_ c: CategoryID, _ value: Bool, _ query: String) {
        for i in items.indices where items[i].category == c && items[i].matches(query) {
            items[i].selected = value
        }
        updateBadge()
    }

    func stop() {
        stopRequested = true
        status = "Stopping after this category…"
    }

    func scanAll() async {
        guard !isScanning else { return }
        isScanning = true
        needsFDA = false
        stopRequested = false
        let home = FileManager.default.homeDirectoryForCurrentUser
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
        items = []
        notes = [:]
        for c in CategoryID.allCases { states[c] = .idle }
        for c in CategoryID.allCases {
            if stopRequested { break }
            await scan(c, home: home, running: running)
        }
        isScanning = false
        hasScanned = true
        let t = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short)
        status = (stopRequested ? "Scan stopped at " : "Scanned at ") + "\(t) · \(fmt(total(items))) of junk found"
        stopRequested = false
        updateBadge()
    }

    func rescan(_ c: CategoryID) async {
        guard !isScanning else { return }
        isScanning = true
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
        items.removeAll { $0.category == c }
        await scan(c, home: FileManager.default.homeDirectoryForCurrentUser, running: running)
        isScanning = false
        updateBadge()
    }

    private func scan(_ c: CategoryID, home: URL, running: Set<String>) async {
        states[c] = .scanning
        notes[c] = nil
        status = "Scanning \(c.title.lowercased())…"
        let taken = Set(items.map { $0.url.path })
        let r = await Task.detached(priority: .userInitiated) { () -> ScanResult in
            Scanner.scan(c, home: home, running: running, taken: taken)
        }.value
        items.append(contentsOf: r.items)
        if let e = r.error {
            states[c] = .failed
            let denied = e.lowercased().contains("permission") || e.lowercased().contains("not permitted")
            notes[c] = denied ? "macOS blocked this folder. Click Full Disk Access… in the toolbar, turn Sweep on, then Rescan." : "Couldn't scan: \(e)"
            if denied { needsFDA = true }
        } else {
            states[c] = .done
            if r.blocked > 0 {
                notes[c] = "\(r.blocked) item(s) are protected by macOS. Give Sweep Full Disk Access to include them."
                needsFDA = true
            }
        }
    }

    func requestClean(nav: NavStore) {
        let sel = selectedItems
        let items = sel.map { TrashItem(url: $0.url, name: $0.name, size: $0.size, forcePermanent: $0.category == .trash, note: $0.category.title) }
        nav.ask("Clean \(fmt(total(sel)))?", items) { [weak self] urls in self?.removed(urls) }
    }

    func removed(_ urls: [URL]) {
        let gone = Set(urls.map { $0.path })
        items.removeAll { gone.contains($0.url.path) }
        updateBadge()
    }

    func updateBadge() {
        let s = total(selectedItems)
        NSApp.dockTile.badgeLabel = s > 0 ? fmt(s) : nil
    }

    func openFDA() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(u)
        }
    }

    var categorySlices: [Slice] {
        var out: [Slice] = []
        for c in CategoryID.allCases {
            let b = total(items(in: c))
            if b > 0 { out.append(Slice(label: c.title, bytes: b, rank: 0)) }
        }
        out.sort { $0.bytes > $1.bytes }
        return out.enumerated().map { Slice(label: $0.element.label, bytes: $0.element.bytes, rank: $0.offset) }
    }
}

// MARK: - App

@main
struct SweepApp: App {
    @StateObject private var nav = NavStore()
    @StateObject private var cleanup = CleanupStore()
    @StateObject private var devices = DeviceStore()
    @StateObject private var home = AnalysisModel(root: FileManager.default.homeDirectoryForCurrentUser, skipSystem: false)
    @StateObject private var dups = DuplicatesModel()
    @StateObject private var apps = AppsModel()

    var body: some Scene {
        Window("Sweep", id: "main") {
            ContentView()
                .environmentObject(nav)
                .environmentObject(cleanup)
                .environmentObject(devices)
                .environmentObject(home)
                .environmentObject(dups)
                .environmentObject(apps)
                .frame(minWidth: 900, minHeight: 560)
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandMenu("Sweep") {
                Button("Scan for Junk") { Task { await cleanup.scanAll() } }
                    .keyboardShortcut("r", modifiers: .command)
                Button("Clean Selected Junk…") { cleanup.requestClean(nav: nav) }
                    .keyboardShortcut(.delete, modifiers: .command)
                Divider()
                Button("Overview") { nav.page = .overview }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Find Duplicates…") { nav.page = .duplicates; dups.choose() }
                Button("Apps & Uninstaller") { nav.page = .apps }
                Divider()
                Button("Eject Selected Drives") { devices.ejectSelected() }
                    .disabled(devices.selectedForEject.isEmpty || devices.isEjecting)
                Button("Eject All Drives") { devices.ejectAll() }
                    .keyboardShortcut("e", modifiers: [.command, .option])
                    .disabled(devices.ejectableVolumes.isEmpty || devices.isEjecting)
                Button("Unmount Selected Drives") { devices.unmountSelected() }
                    .disabled(devices.selectedForEject.isEmpty || devices.isEjecting)
                Button("Unmount All Drives") { devices.unmountAll() }
                    .keyboardShortcut("u", modifiers: [.command, .option])
                    .disabled(devices.ejectableVolumes.isEmpty || devices.isEjecting)
                Button("Mount All Drives") { devices.mountAll() }
                    .keyboardShortcut("m", modifiers: [.command, .option])
                    .disabled(devices.unmounted.isEmpty)
            }
        }

        MenuBarExtra {
            MenuBarDrivesView()
                .environmentObject(devices)
        } label: {
            Image(systemName: devices.ejectableVolumes.isEmpty ? "eject" : "eject.fill")
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Shared pieces

/// Black button with white text in light mode, white with black text in dark mode.
/// Primary button: teal fill with white text. `secondary: true` gives a soft tinted outline button.
struct MonoButtonStyle: ButtonStyle {
    var large = false
    var secondary = false
    var tint: Color = Theme.accent
    @Environment(\.isEnabled) var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 14 : 13, weight: .semibold))
            .padding(.horizontal, large ? 18 : 14)
            .padding(.vertical, large ? 10 : 7)
            .foregroundStyle(secondary ? tint : Color.white)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(secondary
                          ? AnyShapeStyle(tint.opacity(configuration.isPressed ? 0.22 : 0.12))
                          : AnyShapeStyle(LinearGradient(colors: [tint, tint == Theme.accent ? Theme.sky : tint.opacity(0.75)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing)))
            )
            .shadow(color: secondary || !isEnabled ? Color.clear : tint.opacity(0.35), radius: 8, y: 3)
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(secondary ? tint.opacity(0.35) : Color.clear, lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

struct Card<Content: View>: View {
    let title: String?
    let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title = title {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(LinearGradient(colors: [Color.primary.opacity(0.14), Color.primary.opacity(0.03)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var icon: String? = nil
    var tint: Color = Theme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let icon = icon {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.15)))
            }
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }
}

struct CapacityBar: View {
    let fraction: Double
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.09))
                Capsule()
                    .fill(LinearGradient(colors: [Theme.usage(fraction).opacity(0.75), Theme.usage(fraction)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(0, min(1, fraction)) * g.size.width)
            }
        }
        .frame(height: height)
    }
}

struct LegendList: View {
    let slices: [Slice]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(slices) { s in
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2).fill(shade(s, slices.count)).frame(width: 10, height: 10)
                    Text(s.label).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(fmt(s.bytes)).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
    }
}

struct DonutChart: View {
    let slices: [Slice]
    let centerValue: String
    let centerTitle: String

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            Chart(slices) { s in
                SectorMark(angle: .value("Size", Double(max(s.bytes, 0))), innerRadius: .ratio(0.62), angularInset: 1.5)
                    .cornerRadius(3)
                    .foregroundStyle(shade(s, slices.count))
            }
            .chartLegend(.hidden)
            .frame(width: 170, height: 170)
            .overlay {
                VStack(spacing: 2) {
                    Text(centerValue).font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(centerTitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            LegendList(slices: slices)
        }
    }
}

struct HBarChart: View {
    let slices: [Slice]

    var body: some View {
        Chart(slices) { s in
            BarMark(x: .value("GB", Double(s.bytes) / 1e9), y: .value("Name", s.label))
                .foregroundStyle(shade(s, slices.count))
                .cornerRadius(3)
                .annotation(position: .trailing, alignment: .leading) {
                    Text(fmt(s.bytes)).font(.caption).foregroundStyle(.secondary)
                }
        }
        .chartXAxisLabel("GB")
        .chartLegend(.hidden)
        .frame(height: CGFloat(max(slices.count, 1)) * 28 + 36)
    }
}

struct ColumnChart: View {
    let slices: [Slice]

    var body: some View {
        Chart(slices) { s in
            BarMark(x: .value("When", s.label), y: .value("GB", Double(s.bytes) / 1e9))
                .foregroundStyle(shade(s, slices.count))
                .cornerRadius(3)
                .annotation(position: .top) {
                    Text(fmt(s.bytes)).font(.caption2).foregroundStyle(.secondary)
                }
        }
        .chartYAxisLabel("GB")
        .chartLegend(.hidden)
        .frame(height: 210)
    }
}

func revealInFinder(_ url: URL) {
    NSWorkspace.shared.activateFileViewerSelecting([url])
}

func copyPath(_ url: URL) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(url.path, forType: .string)
}

// MARK: - Root

struct ContentView: View {
    @EnvironmentObject var nav: NavStore
    @EnvironmentObject var cleanup: CleanupStore
    @EnvironmentObject var devices: DeviceStore
    @EnvironmentObject var home: AnalysisModel
    @AppStorage("showDrivesPanel") private var showDrives = true

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 240, ideal: 270, max: 340)
        } detail: {
            DetailRouter()
                .background(AuroraBackground(animated: false, intensity: 0.45))
                .inspector(isPresented: $showDrives) {
                    ScrollView {
                        DrivesPanel(compact: true, onOpen: { v in nav.page = .device(v.id) })
                            .padding(16)
                    }
                    .inspectorColumnWidth(min: 320, ideal: 360, max: 460)
                }
        }
        .navigationTitle("Sweep")
        .tint(Theme.accent)
        .searchable(text: $nav.query, placement: .toolbar, prompt: "Filter")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    showDrives.toggle()
                } label: {
                    Label(showDrives ? "Hide Drives" : "Show Drives", systemImage: "externaldrive")
                }
                .help("Show or hide the drives panel on the right")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if cleanup.needsFDA {
                    Button("Full Disk Access…") { cleanup.openFDA() }
                        .help("Lets Sweep read protected folders like the Trash, Mail and app containers")
                }
                if cleanup.isScanning {
                    Button {
                        cleanup.stop()
                    } label: {
                        Label("Stop Scan", systemImage: "stop.circle")
                    }
                    .disabled(cleanup.stopRequested)
                } else {
                    Button {
                        Task { await cleanup.scanAll() }
                    } label: {
                        Label(cleanup.hasScanned ? "Scan Again" : "Scan for Junk", systemImage: "arrow.clockwise")
                    }
                    .help("Scan for junk files")
                }
                Button {
                    cleanup.requestClean(nav: nav)
                } label: {
                    Label("Clean \(fmt(cleanup.total(cleanup.selectedItems)))", systemImage: "trash")
                        .labelStyle(.titleAndIcon)
                }
                .disabled(cleanup.selectedItems.isEmpty || nav.working)
                .help("Clean all ticked junk, in every category")
            }
        }
        .sheet(item: $nav.request) { req in
            ConfirmSheet(request: req)
                .environmentObject(nav)
                .environmentObject(devices)
                .interactiveDismissDisabled(nav.working)
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in devices.refresh() }
        .task {
            if !cleanup.hasScanned {
                await cleanup.scanAll()
                if home.result == nil { await home.run() }
            }
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject var nav: NavStore
    @EnvironmentObject var devices: DeviceStore

    var body: some View {
        List(selection: $nav.page) {
            Section("Sweep") {
                Label("Overview", systemImage: "chart.pie").tag(Page.overview)
            }
            Section("Devices") {
                ForEach(devices.volumes) { v in
                    DeviceRow(volume: v).tag(Page.device(v.id))
                }
                if devices.volumes.isEmpty {
                    Text("No drives found").foregroundStyle(.secondary)
                }
            }
            Section("Clean Up") {
                ForEach(CategoryID.allCases) { c in
                    CategoryRow(c: c).tag(Page.cleanup(c))
                }
            }
            Section("Advanced Tools") {
                Label("Duplicate Finder", systemImage: "doc.on.doc").tag(Page.duplicates)
                Label("Apps & Uninstaller", systemImage: "square.grid.2x2").tag(Page.apps)
            }
        }
        .listStyle(.sidebar)
    }
}

struct DeviceRow: View {
    let volume: VolumeInfo
    @EnvironmentObject var devices: DeviceStore

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: volume.symbol).frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(volume.name).lineLimit(1)
                CapacityBar(fraction: volume.fraction, height: 4)
                Text("\(fmt(volume.free)) free of \(fmt(volume.total))").font(.caption).foregroundStyle(.secondary)
            }
            if devices.ejecting.contains(volume.id) {
                ProgressView().controlSize(.small)
            } else if volume.canEject {
                Button {
                    devices.eject(volume)
                } label: {
                    Image(systemName: "eject")
                }
                .buttonStyle(.plain)
                .help("Safely eject \(volume.name)")
            }
        }
        .padding(.vertical, 2)
    }
}

struct CategoryRow: View {
    let c: CategoryID
    @EnvironmentObject var cleanup: CleanupStore

    var body: some View {
        let all = cleanup.items(in: c)
        let sel = all.filter { $0.selected }
        HStack(spacing: 8) {
            Button {
                cleanup.toggleAll(c)
            } label: {
                Image(systemName: sel.isEmpty ? "square" : (sel.count == all.count ? "checkmark.square.fill" : "minus.square.fill"))
                    .foregroundStyle(sel.isEmpty ? Color.secondary : Color.ink)
            }
            .buttonStyle(.plain)
            .disabled(all.isEmpty)
            Image(systemName: c.symbol).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(c.title).lineLimit(1)
                Text(cleanup.subtitle(c)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if cleanup.state(c) == .scanning {
                ProgressView().controlSize(.small)
            } else if !all.isEmpty {
                Text(fmt(cleanup.total(all))).monospacedDigit().foregroundStyle(.secondary).font(.callout)
            }
        }
        .padding(.vertical, 2)
    }
}

struct DetailRouter: View {
    @EnvironmentObject var nav: NavStore
    @EnvironmentObject var devices: DeviceStore

    var body: some View {
        switch nav.page ?? .overview {
        case .overview:
            OverviewView()
        case .device(let id):
            if let v = devices.volumes.first(where: { $0.id == id }) {
                DeviceView(volume: v, browser: devices.browser(for: v), analysis: devices.analysis(for: v))
                    .id(v.id)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "externaldrive.badge.xmark").font(.system(size: 34))
                    Text(devices.message ?? "This device was ejected or disconnected.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .cleanup(let c):
            CleanupView(c: c)
        case .duplicates:
            DuplicatesView()
        case .apps:
            AppsView()
        }
    }
}

// MARK: - Overview dashboard

struct OverviewView: View {
    @EnvironmentObject var nav: NavStore
    @EnvironmentObject var cleanup: CleanupStore
    @EnvironmentObject var devices: DeviceStore
    @EnvironmentObject var home: AnalysisModel
    @AppStorage("showDrivesPanel") private var showDrives = true

    var body: some View {
        let junk = cleanup.total(cleanup.items)
        let selected = cleanup.total(cleanup.selectedItems)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    ShimmerTitle(text: "Overview", size: 32)
                    Spacer()
                    if cleanup.isScanning { ProgressView().controlSize(.small) }
                    Text(cleanup.status).foregroundStyle(.secondary).lineLimit(1)
                }

                if !showDrives {
                    Card {
                        DrivesPanel(onOpen: { v in nav.page = .device(v.id) })
                    }
                }

                if let root = devices.rootVolume {
                    HStack(alignment: .top, spacing: 16) {
                        Card("\(root.name) storage") {
                            DonutChart(slices: [
                                Slice(label: "Junk found", bytes: min(junk, root.used), rank: 0, opacity: 0.95),
                                Slice(label: "Other used space", bytes: max(0, root.used - junk), rank: 1, opacity: 0.45),
                                Slice(label: "Free", bytes: root.free, rank: 2, opacity: 0.1),
                            ], centerValue: fmt(root.free), centerTitle: "free")
                        }
                        VStack(spacing: 12) {
                            HStack(spacing: 12) {
                                StatTile(label: "Used", value: fmt(root.used), icon: "internaldrive", tint: Theme.indigo)
                                StatTile(label: "Free", value: fmt(root.free), icon: "checkmark.circle", tint: Theme.accent)
                            }
                            HStack(spacing: 12) {
                                StatTile(label: "Junk found", value: fmt(junk), icon: "sparkles", tint: Theme.amber)
                                StatTile(label: "Selected to clean", value: fmt(selected), icon: "trash", tint: Theme.coral)
                            }
                            HStack(spacing: 12) {
                                StatTile(label: "Devices connected", value: "\(devices.volumes.count)", icon: "externaldrive", tint: Theme.sky)
                                StatTile(label: "Files in home folder", value: home.result.map { $0.files.formatted() } ?? "–", icon: "doc.on.doc", tint: Theme.violet)
                            }
                            Button {
                                cleanup.requestClean(nav: nav)
                            } label: {
                                Text("Clean \(fmt(selected)) now").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(MonoButtonStyle(large: true))
                            .disabled(selected == 0 || nav.working)
                        }
                        .frame(maxWidth: 420)
                    }
                }

                Card("Junk found by category") {
                    if cleanup.categorySlices.isEmpty {
                        Text(cleanup.isScanning ? "Scanning…" : "No junk found yet. Click Scan for Junk.").foregroundStyle(.secondary)
                    } else {
                        HBarChart(slices: cleanup.categorySlices)
                    }
                }

                AnalyticsSection(analysis: home, title: "your home folder")
            }
            .padding(20)
        }
    }
}

// MARK: - Drives & eject (right panel, Overview card and menu bar)

struct DrivesPanel: View {
    var compact = false
    var onOpen: ((VolumeInfo) -> Void)? = nil
    @EnvironmentObject var devices: DeviceStore

    var body: some View {
        let ejectable = devices.ejectableVolumes
        let selected = devices.selectedForEject
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Drives").font(.system(size: compact ? 17 : 20, weight: .bold))
                Text("\(devices.volumes.count)")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.accent.opacity(0.15)))
                    .foregroundStyle(Theme.accent)
                Spacer()
                Button {
                    devices.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Look for drives again")
                if !ejectable.isEmpty {
                    Button(devices.allSelected ? "Deselect all" : "Select all") {
                        devices.selectAll(!devices.allSelected)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .disabled(devices.isEjecting)
                }
            }

            // Drives
            if devices.volumes.isEmpty {
                Text("No drives found").foregroundStyle(.secondary)
            } else if compact {
                VStack(spacing: 8) {
                    ForEach(devices.volumes) { v in DriveTile(volume: v, onOpen: onOpen) }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 10)], spacing: 10) {
                    ForEach(devices.volumes) { v in DriveTile(volume: v, onOpen: onOpen) }
                }
            }

            // Actions
            if !ejectable.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            devices.ejectSelected()
                        } label: {
                            Label(selected.isEmpty ? "Eject Selected" : "Eject \(selected.count)", systemImage: "eject")
                                .frame(maxWidth: compact ? CGFloat.infinity : nil)
                        }
                        .buttonStyle(MonoButtonStyle())
                        .help("Safely eject the ticked drives so you can unplug them")
                        Button {
                            devices.unmountSelected()
                        } label: {
                            Label(selected.isEmpty ? "Unmount Selected" : "Unmount \(selected.count)", systemImage: "externaldrive.badge.minus")
                                .frame(maxWidth: compact ? CGFloat.infinity : nil)
                        }
                        .buttonStyle(MonoButtonStyle(tint: Theme.indigo))
                        .help("Unmount the ticked drives but keep them connected, so you can mount them again")
                    }
                    .disabled(selected.isEmpty || devices.isEjecting)
                    HStack(spacing: 8) {
                        Button {
                            devices.ejectAll()
                        } label: {
                            Label("Eject All", systemImage: "eject.fill")
                                .frame(maxWidth: compact ? CGFloat.infinity : nil)
                        }
                        .buttonStyle(MonoButtonStyle(secondary: true))
                        .help("Safely eject every external drive")
                        Button {
                            devices.unmountAll()
                        } label: {
                            Label("Unmount All", systemImage: "externaldrive.badge.minus")
                                .frame(maxWidth: compact ? CGFloat.infinity : nil)
                        }
                        .buttonStyle(MonoButtonStyle(secondary: true, tint: Theme.indigo))
                        .help("Unmount every external drive but keep them connected")
                    }
                    .disabled(devices.isEjecting)
                }
            }

            // Connected but not mounted
            if !devices.unmounted.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("NOT MOUNTED").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                        Text("\(devices.unmounted.count)").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.indigo)
                        Spacer()
                        if devices.unmounted.count > 1 {
                            Button("Mount All") { devices.mountAll() }
                                .buttonStyle(.plain)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .disabled(!devices.mounting.isEmpty)
                        }
                    }
                    ForEach(devices.unmounted) { u in UnmountedTile(volume: u) }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let m = devices.message {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: devices.isEjecting ? "hourglass" : "info.circle")
                        .foregroundStyle(Theme.accent)
                    Text(m).fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent.opacity(0.08)))
            }
        }
    }
}

/// One drive. Click anywhere on the tile to tick it for ejecting.
struct DriveTile: View {
    let volume: VolumeInfo
    var onOpen: ((VolumeInfo) -> Void)? = nil
    @EnvironmentObject var devices: DeviceStore

    var body: some View {
        let busy = devices.ejecting.contains(volume.id)
        let on = devices.isSelected(volume)
        let tint = volume.isRoot ? Theme.indigo : (volume.isNetwork ? Theme.violet : Theme.accent)
        HStack(spacing: 12) {
            // Selection indicator
            Group {
                if volume.canEject {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(on ? Theme.accent : Color.secondary)
                } else {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(Color.secondary.opacity(0.6))
                        .font(.system(size: 12))
                }
            }
            .font(.system(size: 18))
            .frame(width: 20)

            Image(systemName: volume.symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.14)))

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(volume.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(volume.kindLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    Spacer(minLength: 4)
                    Text("\(Int((volume.fraction * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.usage(volume.fraction))
                }
                CapacityBar(fraction: volume.fraction, height: 6)
                Text("\(fmt(volume.free)) free of \(fmt(volume.total))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if busy {
                ProgressView().controlSize(.small).frame(width: 28)
            } else if volume.canEject {
                VStack(spacing: 6) {
                    Button {
                        devices.eject(volume)
                    } label: {
                        Image(systemName: "eject.fill")
                            .font(.system(size: 11))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Theme.accent.opacity(0.12)))
                            .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .help("Safely eject \(volume.name)")
                    Button {
                        devices.unmount(volume)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Theme.indigo.opacity(0.12)))
                            .foregroundStyle(Theme.indigo)
                    }
                    .buttonStyle(.plain)
                    .help("Unmount \(volume.name) (stays connected, mount it again any time)")
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(on ? Theme.accent.opacity(0.10) : Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(on ? Theme.accent.opacity(0.55) : Theme.stroke, lineWidth: 1)
        )
        .opacity(busy ? 0.6 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture {
            if volume.canEject && !busy { devices.setSelected(volume, !on) }
        }
        .contextMenu {
            if let onOpen = onOpen {
                Button("Open in Sweep") { onOpen(volume) }
            }
            Button("Open in Finder") { NSWorkspace.shared.open(volume.url) }
            if volume.canEject {
                Divider()
                Button(on ? "Untick" : "Tick for Eject") { devices.setSelected(volume, !on) }
                Button("Eject \(volume.name)") { devices.eject(volume) }
                Button("Unmount \(volume.name)") { devices.unmount(volume) }
            }
        }
        .help(volume.canEject ? "Click to tick \(volume.name). Right-click for more." : "This Mac's own disk can't be ejected")
    }
}

/// A volume that's connected but not mounted, with a Mount button.
struct UnmountedTile: View {
    let volume: UnmountedVolume
    @EnvironmentObject var devices: DeviceStore

    var body: some View {
        let busy = devices.mounting.contains(volume.id)
        HStack(spacing: 12) {
            Image(systemName: "externaldrive.badge.xmark")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.secondary)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
            VStack(alignment: .leading, spacing: 3) {
                Text(volume.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text([volume.size > 0 ? fmt(volume.size) : nil, volume.id, "not mounted"].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if busy {
                ProgressView().controlSize(.small)
            } else {
                Button {
                    devices.mount(volume)
                } label: {
                    Label("Mount", systemImage: "externaldrive.badge.plus")
                }
                .buttonStyle(MonoButtonStyle(tint: Theme.accent))
                .help("Mount \(volume.name) so you can use it again")
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .foregroundStyle(Color.primary.opacity(0.2))
        )
    }
}

struct MenuBarDrivesView: View {
    @EnvironmentObject var devices: DeviceStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DrivesPanel(compact: true)
            Divider()
            HStack {
                Button("Open Sweep") {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(width: 380)
        .tint(Theme.accent)
        .onAppear { devices.refresh() }
    }
}

// MARK: - Look & motion (aurora background, shimmer titles, radar)

/// Soft blurred colour blobs that slowly drift. `animated: false` draws them once (cheap).
struct AuroraBackground: View {
    var animated = true
    var intensity: Double = 1

    var body: some View {
        if animated {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                blobs(ctx.date.timeIntervalSinceReferenceDate)
            }
        } else {
            blobs(12)
        }
    }

    func blobs(_ t: Double) -> some View {
        GeometryReader { g in
            let w = g.size.width
            let h = g.size.height
            ZStack {
                Circle().fill(Theme.accent.opacity(0.34 * intensity))
                    .frame(width: w * 0.7, height: w * 0.7)
                    .offset(x: CGFloat(cos(t * 0.21)) * w * 0.22 - w * 0.25, y: CGFloat(sin(t * 0.17)) * h * 0.18 - h * 0.3)
                Circle().fill(Theme.indigo.opacity(0.30 * intensity))
                    .frame(width: w * 0.6, height: w * 0.6)
                    .offset(x: CGFloat(sin(t * 0.13)) * w * 0.28 + w * 0.3, y: CGFloat(cos(t * 0.19)) * h * 0.2 + h * 0.05)
                Circle().fill(Theme.violet.opacity(0.22 * intensity))
                    .frame(width: w * 0.5, height: w * 0.5)
                    .offset(x: CGFloat(cos(t * 0.11 + 2)) * w * 0.3, y: CGFloat(sin(t * 0.23 + 1)) * h * 0.25 + h * 0.35)
            }
            .frame(width: w, height: h)
            .blur(radius: 90)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Big rounded title with a slowly moving teal → blue → violet gradient.
struct ShimmerTitle: View {
    let text: String
    var size: CGFloat = 30

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let p = (sin(ctx.date.timeIntervalSinceReferenceDate * 0.9) + 1) / 2
            Text(text)
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .foregroundStyle(LinearGradient(colors: [Theme.accent, Theme.sky, Theme.violet, Theme.accent],
                                                startPoint: UnitPoint(x: -1 + p, y: 0),
                                                endPoint: UnitPoint(x: 1 + p, y: 1)))
        }
    }
}

/// Pulsing rings and a sweeping arc, shown while scanning.
struct RadarPulse: View {
    var color: Color = Theme.accent
    var symbol = "externaldrive.fill"

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    let ph = (t * 0.55 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    Circle()
                        .stroke(color.opacity(0.9 * (1 - ph)), lineWidth: 2)
                        .scaleEffect(0.3 + ph * 0.9)
                }
                Circle()
                    .trim(from: 0, to: 0.28)
                    .stroke(AngularGradient(colors: [color.opacity(0), color], center: .center),
                            style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.radians(t * 2.6))
                    .padding(18)
                Image(systemName: symbol)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(color)
                    .scaleEffect(1 + 0.06 * sin(t * 4))
            }
        }
    }
}

struct Badge: View {
    let text: String
    var color: Color = Theme.accent
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon = icon { Image(systemName: icon).font(.system(size: 9, weight: .bold)) }
            Text(text).font(.system(size: 10, weight: .bold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.15)))
        .foregroundStyle(color)
        .fixedSize()
    }
}

// MARK: - Analytics (home folder or any drive)

struct AnalyticsSection: View {
    @ObservedObject var analysis: AnalysisModel
    @EnvironmentObject var nav: NavStore
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("What's using space on \(title)").font(.title2.bold())
                    Text(statusText).foregroundStyle(.secondary)
                }
                Spacer()
                if analysis.running {
                    ProgressView().controlSize(.small)
                    Text("\(analysis.filesSeen.formatted()) files read").monospacedDigit().foregroundStyle(.secondary)
                } else {
                    Button(analysis.result == nil ? "Analyze" : "Analyze Again") {
                        Task { await analysis.run() }
                    }
                    .buttonStyle(MonoButtonStyle())
                }
            }
            if let r = analysis.result {
                HStack(alignment: .top, spacing: 16) {
                    Card("By file type") {
                        DonutChart(slices: analysis.kindSlices, centerValue: fmt(r.total), centerTitle: "\(r.files.formatted()) files")
                    }
                    Card("By last change") {
                        ColumnChart(slices: analysis.ageSlices)
                    }
                }
                Card("Biggest folders") {
                    HBarChart(slices: analysis.folderSlices)
                }
                Card("Biggest files") {
                    if r.biggest.isEmpty {
                        Text("No files over 50 MB.").foregroundStyle(.secondary)
                    }
                    ForEach(Array(r.biggest.prefix(15))) { f in
                        HStack(spacing: 10) {
                            Image(systemName: FileKind.of(f.url.pathExtension, path: f.path).symbol).frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(f.name).lineLimit(1).truncationMode(.middle)
                                Text(f.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            if let m = f.modified { Text(relative(m)).font(.caption).foregroundStyle(.secondary) }
                            Text(fmt(f.size)).monospacedDigit().frame(width: 80, alignment: .trailing)
                            Button { revealInFinder(f.url) } label: { Image(systemName: "magnifyingglass") }
                                .buttonStyle(.borderless).help("Show in Finder")
                            Button {
                                let model = analysis
                                nav.ask("Remove \(f.name)?", [TrashItem(url: f.url, name: f.name, size: f.size, forcePermanent: false, note: nil)]) { urls in
                                    model.removedFiles(urls)
                                }
                            } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless).help("Move to Trash")
                        }
                        Divider()
                    }
                }
            } else if !analysis.running {
                Card {
                    Text("Analyze to see charts of file types, file ages, the biggest folders and the biggest files. It reads every file once, which takes a minute or two on a full drive.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var statusText: String {
        if analysis.running { return "Reading files…" }
        if let d = analysis.finishedAt {
            return "Analyzed \(relative(d)) · \(analysis.root.path)"
        }
        return analysis.root.path
    }
}

// MARK: - Device page (Finder-style browser + analytics)

struct DeviceView: View {
    let volume: VolumeInfo
    @ObservedObject var browser: BrowserModel
    @ObservedObject var analysis: AnalysisModel
    @EnvironmentObject var devices: DeviceStore

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                Image(systemName: volume.symbol).font(.system(size: 32))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(volume.name).font(.title2.bold())
                        Text(volume.kindLabel)
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .overlay(Capsule().stroke(Color.primary.opacity(0.3)))
                    }
                    Text("\(fmt(volume.used)) used of \(fmt(volume.total)) · \(fmt(volume.free)) free" + (volume.format.isEmpty ? "" : " · \(volume.format)"))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    CapacityBar(fraction: volume.fraction, height: 10)
                        .frame(maxWidth: 520)
                    if let m = devices.message {
                        Text(m).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Picker("", selection: $browser.tab) {
                    Text("Files").tag(DeviceTab.files)
                    Text("Analytics").tag(DeviceTab.analytics)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
                Button("Open in Finder") { NSWorkspace.shared.open(volume.url) }
                if volume.canEject {
                    Button {
                        devices.eject(volume)
                    } label: {
                        Label(devices.ejecting.contains(volume.id) ? "Ejecting…" : "Eject", systemImage: "eject")
                    }
                    .buttonStyle(MonoButtonStyle())
                    .disabled(devices.ejecting.contains(volume.id))
                }
            }
            .padding(16)
            .background(Color.primary.opacity(0.035))
            Divider()
            if browser.tab == .files {
                FileBrowserView(browser: browser)
            } else {
                ScrollView {
                    AnalyticsSection(analysis: analysis, title: volume.name)
                        .padding(20)
                }
            }
        }
    }
}

struct FileBrowserView: View {
    @ObservedObject var browser: BrowserModel
    @EnvironmentObject var nav: NavStore

    var body: some View {
        let items = browser.visible(nav.query)
        let maxSize = max(items.compactMap { $0.size }.max() ?? 1, 1)
        let total = items.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
        let topSlices = Array(Slice.top(Dictionary(items.map { ($0.name, $0.size ?? 0) }, uniquingKeysWith: +), limit: 6))
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    browser.up()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!browser.canGoUp)
                .help("Back to the enclosing folder")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(Array(browser.crumbs.enumerated()), id: \.offset) { pair in
                            if pair.offset > 0 {
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                            }
                            Button(pair.element.path == "/" ? "Root" : pair.element.lastPathComponent) {
                                browser.go(pair.element)
                            }
                            .buttonStyle(.borderless)
                            .fontWeight(pair.offset == browser.crumbs.count - 1 ? .semibold : .regular)
                        }
                    }
                }
                Spacer(minLength: 8)
                if browser.sizing {
                    ProgressView().controlSize(.small)
                    Text("Sizing folders…").font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Hidden files", isOn: $browser.showHidden).toggleStyle(.checkbox)
                Picker("Sort by", selection: $browser.sort) {
                    ForEach(SortMode.allCases) { m in Text(m.title).tag(m) }
                }
                .frame(width: 170)
                Button {
                    revealInFinder(browser.path)
                } label: {
                    Image(systemName: "folder")
                }
                .help("Show this folder in Finder")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            if let err = browser.error {
                VStack(spacing: 8) {
                    Image(systemName: "lock").font(.system(size: 28))
                    Text("Can't open this folder: \(err)").multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Text("Give Sweep Full Disk Access in System Settings → Privacy & Security to open protected folders.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else if items.isEmpty {
                Text("This folder is empty.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    if !browser.sizing && topSlices.count > 1 {
                        Section("What's taking space here") {
                            HBarChart(slices: topSlices).padding(.vertical, 4)
                        }
                    }
                    Section("\(items.count) items") {
                        ForEach(items) { e in
                            EntryRow(entry: e, maxSize: maxSize, checked: browser.checked.contains(e.id),
                                     onToggle: { browser.toggle(e.id) },
                                     onOpen: { browser.open(e) },
                                     onTrash: { trash([e]) })
                        }
                    }
                }
                .listStyle(.inset)
            }
            Divider()
            HStack {
                Text("\(items.count) items · \(fmt(total))").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                if !browser.checked.isEmpty {
                    Button("Clear Selection") { browser.checked = [] }
                    Button("Move \(browser.checked.count) to Trash…") {
                        trash(items.filter { browser.checked.contains($0.id) })
                    }
                    .buttonStyle(MonoButtonStyle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    func trash(_ es: [FSEntry]) {
        let items = es.map { TrashItem(url: $0.url, name: $0.name, size: $0.size ?? 0, forcePermanent: false, note: $0.isDir ? "Folder" : nil) }
        let title = es.count == 1 ? "Remove \(es[0].name)?" : "Remove \(es.count) items?"
        let model = browser
        nav.ask(title, items) { urls in model.removed(urls) }
    }
}

struct EntryRow: View {
    let entry: FSEntry
    let maxSize: Int64
    let checked: Bool
    let onToggle: () -> Void
    let onOpen: () -> Void
    let onTrash: () -> Void

    var body: some View {
        let frac = Double(max(entry.size ?? 0, 0)) / Double(maxSize)
        HStack(spacing: 10) {
            Button(action: onToggle) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .foregroundStyle(checked ? Color.ink : Color.secondary)
            }
            .buttonStyle(.plain)
            Image(systemName: entry.kind.symbol).frame(width: 20).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name).lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            CapacityBar(fraction: frac, height: 6).frame(width: 110)
            Text(entry.size.map { fmt($0) } ?? (entry.isDir ? "…" : "–"))
                .monospacedDigit()
                .frame(width: 80, alignment: .trailing)
            if entry.isDir && !entry.isPackage {
                Button(action: onOpen) { Image(systemName: "chevron.right") }
                    .buttonStyle(.borderless)
                    .help("Open folder")
            } else {
                Color.clear.frame(width: 14, height: 1)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onOpen)
        .contextMenu {
            Button(entry.isDir && !entry.isPackage ? "Open Folder" : "Open") { onOpen() }
            Button("Show in Finder") { revealInFinder(entry.url) }
            Button("Copy Path") { copyPath(entry.url) }
            Divider()
            Button("Move to Trash…") { onTrash() }
        }
    }

    private var subtitle: String {
        var parts = [entry.kind == .folder ? "Folder" : entry.kind.rawValue]
        if let m = entry.modified { parts.append("modified " + relative(m)) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Clean Up pages

struct CleanupView: View {
    let c: CategoryID
    @EnvironmentObject var cleanup: CleanupStore
    @EnvironmentObject var nav: NavStore

    var body: some View {
        let catItems = cleanup.items(in: c)
        let visible = cleanup.visibleItems(c, nav.query)
        let small = catItems.filter { $0.size < CleanupStore.smallLimit && c != .residue && c != .trash }
        Group {
            if visible.isEmpty {
                VStack(spacing: 10) {
                    switch cleanup.state(c) {
                    case .scanning:
                        ProgressView()
                        Text("Scanning…").foregroundStyle(.secondary)
                    case .idle:
                        Image(systemName: "sparkles").font(.system(size: 30))
                        Text("Click Scan for Junk in the toolbar.").foregroundStyle(.secondary)
                    case .failed:
                        Image(systemName: "lock").font(.system(size: 30))
                        Text("macOS blocked this folder. Click Full Disk Access… in the toolbar, turn Sweep on, then Rescan.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
                    case .done:
                        Image(systemName: "checkmark.circle").font(.system(size: 30))
                        Text(small.isEmpty ? "Nothing to clean here." : "Only small items (under 1 MB) here. Tick “Show items under 1 MB” to see them.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(visible) { item in
                    ItemRow(item: item)
                }
                .listStyle(.inset)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Label(c.title, systemImage: c.symbol).font(.system(size: 20, weight: .bold))
                    Spacer()
                    if !catItems.isEmpty {
                        Text("\(catItems.count) items · \(fmt(cleanup.total(catItems)))").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Text(c.blurb).font(.callout).foregroundStyle(.secondary).lineLimit(2).help(c.blurb)
                if let note = cleanup.notes[c] {
                    Label(note, systemImage: "exclamationmark.triangle.fill").font(.callout).lineLimit(2).help(note)
                }
                HStack(spacing: 8) {
                    Button("Select All") { cleanup.setAll(c, true, nav.query) }
                    Button("Select None") { cleanup.setAll(c, false, nav.query) }
                    Button("Rescan") { Task { await cleanup.rescan(c) } }
                        .disabled(cleanup.isScanning)
                    if !small.isEmpty {
                        Toggle("Show \(small.count) items under 1 MB", isOn: $cleanup.showSmall)
                            .toggleStyle(.checkbox)
                            .padding(.leading, 8)
                    }
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay(alignment: .bottom) { Divider() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            let sel = cleanup.selectedItems
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(sel.count) items · \(fmt(cleanup.total(sel))) selected").font(.headline).monospacedDigit()
                    Text("Across all categories. Items go to the Trash unless you choose to delete permanently.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    cleanup.requestClean(nav: nav)
                } label: {
                    Text("Clean Selected…").frame(minWidth: 130)
                }
                .buttonStyle(MonoButtonStyle(large: true))
                .disabled(sel.isEmpty || nav.working)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay(alignment: .top) { Divider() }
        }
    }
}

struct ItemRow: View {
    let item: CleanItem
    @EnvironmentObject var cleanup: CleanupStore

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                cleanup.toggle(item.id)
            } label: {
                Image(systemName: item.selected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 15))
                    .foregroundStyle(item.selected ? Color.ink : Color.secondary)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(item.url.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Text(item.info).font(.caption).foregroundStyle(item.risk == nil ? Color.secondary : Color.primary).lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(fmt(item.size)).font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
            Button { revealInFinder(item.url) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help("Show in Finder")
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture { cleanup.toggle(item.id) }
        .contextMenu {
            Button(item.selected ? "Untick" : "Tick to Clean") { cleanup.toggle(item.id) }
            Button("Show in Finder") { revealInFinder(item.url) }
            Button("Copy Path") { copyPath(item.url) }
        }
    }
}

// MARK: - Duplicate finder page

struct DuplicatesView: View {
    @EnvironmentObject var dups: DuplicatesModel
    @EnvironmentObject var nav: NavStore

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Duplicate Finder").font(.title2.bold())
                    Text(dups.folder?.path ?? "Pick a folder or drive. Files are compared by their contents, not their names.")
                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Stepper("Ignore files under \(Int(dups.minMB)) MB", value: $dups.minMB, in: 1...1000, step: 5)
                    .disabled(dups.running)
                if dups.folder != nil {
                    Button("Scan Again") { Task { await dups.scan() } }.disabled(dups.running)
                }
                Button("Choose Folder…") { dups.choose() }
                    .buttonStyle(MonoButtonStyle())
                    .disabled(dups.running)
            }
            .padding(16)
            .background(Color.primary.opacity(0.035))
            Divider()
            if dups.running || !dups.phase.isEmpty {
                HStack(spacing: 8) {
                    if dups.running { ProgressView().controlSize(.small) }
                    Text(dups.phase).foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            if dups.groups.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "doc.on.doc").font(.system(size: 34))
                    Text(dups.folder == nil ? "Choose a folder, for example Downloads, Pictures or an external drive." : (dups.running ? "Searching…" : "No duplicates here."))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section {
                        HStack(spacing: 12) {
                            StatTile(label: "Sets of duplicates", value: "\(dups.groups.count)")
                            StatTile(label: "Space wasted by copies", value: fmt(dups.wasted))
                            StatTile(label: "Selected to remove", value: fmt(dups.checkedBytes))
                        }
                        .padding(.vertical, 4)
                        HBarChart(slices: dups.chartSlices).padding(.vertical, 4)
                    } header: {
                        Text("Most space wasted")
                    }
                    ForEach(dups.groups) { g in
                        Section {
                            ForEach(Array(g.files.enumerated()), id: \.element.id) { pair in
                                DupRow(file: pair.element, isOriginal: pair.offset == 0, checked: dups.checked.contains(pair.element.path)) {
                                    dups.toggle(pair.element, in: g)
                                }
                            }
                        } header: {
                            Text("\(g.files.count) copies · \(fmt(g.size)) each · \(fmt(g.wasted)) wasted")
                        }
                    }
                }
                .listStyle(.inset)
            }
            Divider()
            HStack {
                Text("The oldest copy in each set is kept. You can't tick every copy.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Move \(dups.checked.count) Copies to Trash…") {
                    let files = dups.checkedFiles
                    let model = dups
                    nav.ask("Remove \(files.count) duplicate copies?", files.map { TrashItem(url: $0.url, name: $0.name, size: $0.size, forcePermanent: false, note: "Duplicate") }) { urls in
                        model.removed(urls)
                    }
                }
                .buttonStyle(MonoButtonStyle(large: true))
                .disabled(dups.checked.isEmpty || nav.working)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }
}

struct DupRow: View {
    let file: FileRef
    let isOriginal: Bool
    let checked: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onToggle) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .foregroundStyle(checked ? Color.ink : Color.secondary)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(file.name).lineLimit(1).truncationMode(.middle)
                    if isOriginal {
                        Text("Oldest").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                            .overlay(Capsule().stroke(Color.primary.opacity(0.4)))
                    }
                }
                Text(file.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let m = file.modified { Text(relative(m)).font(.caption).foregroundStyle(.secondary) }
            Button { revealInFinder(file.url) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
        }
        .contentShape(Rectangle())
        .onTapGesture { onToggle() }
    }
}

// MARK: - Apps & uninstaller page

struct AppsView: View {
    @EnvironmentObject var apps: AppsModel
    @EnvironmentObject var nav: NavStore

    var body: some View {
        let q = nav.query.trimmingCharacters(in: .whitespaces).lowercased()
        let shown = apps.apps.filter { q.isEmpty || $0.name.lowercased().contains(q) }
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apps & Uninstaller").font(.title2.bold())
                    Text(apps.apps.isEmpty ? "See how much space each app takes and remove apps together with their leftover files." : "\(apps.apps.count) apps · \(fmt(apps.total))")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if apps.running || apps.preparing { ProgressView().controlSize(.small) }
                Button(apps.apps.isEmpty ? "Scan Apps" : "Scan Again") { Task { await apps.scan() } }
                    .buttonStyle(MonoButtonStyle())
                    .disabled(apps.running)
            }
            .padding(16)
            .background(Color.primary.opacity(0.035))
            Divider()
            if apps.apps.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "square.grid.2x2").font(.system(size: 34))
                    Text(apps.running ? "Measuring apps…" : "Click Scan Apps.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section("Biggest apps") {
                        HBarChart(slices: apps.chartSlices).padding(.vertical, 4)
                    }
                    Section("All apps") {
                        ForEach(shown) { a in
                            AppRow(app: a, checked: apps.checked.contains(a.id)) { apps.toggle(a.id) }
                        }
                    }
                }
                .listStyle(.inset)
            }
            Divider()
            HStack {
                Text("Apps move to the Trash with their caches, preferences and support files. Apple apps can't be removed.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Uninstall \(apps.checked.count) Selected…") {
                    let sel = apps.apps.filter { apps.checked.contains($0.id) }
                    Task { await apps.uninstall(sel, nav: nav) }
                }
                .buttonStyle(MonoButtonStyle(large: true))
                .disabled(apps.checked.isEmpty || apps.preparing || nav.working)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .task { if apps.apps.isEmpty { await apps.scan() } }
    }
}

struct AppRow: View {
    let app: AppEntry
    let checked: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onToggle) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .foregroundStyle(checked ? Color.ink : Color.secondary)
            }
            .buttonStyle(.plain)
            .disabled(app.isApple)
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                .resizable()
                .frame(width: 28, height: 28)
                .saturation(0)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).fontWeight(.medium)
                Text([app.version.map { "Version \($0)" }, app.lastUsed.map { "opened " + relative($0) }, app.isApple ? "Apple app" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(fmt(app.size)).monospacedDigit().font(.system(.body, design: .rounded).weight(.semibold))
            Button { revealInFinder(app.url) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { if !app.isApple { onToggle() } }
    }
}

// MARK: - Confirm & result sheet

struct ConfirmSheet: View {
    let request: TrashRequest
    @EnvironmentObject var nav: NavStore
    @EnvironmentObject var devices: DeviceStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let r = nav.result {
                resultView(r)
            } else {
                confirmView
            }
        }
        .padding(24)
        .frame(width: 560)
    }

    private var confirmView: some View {
        let total = request.items.reduce(Int64(0)) { $0 + $1.size }
        let forced = request.items.filter { $0.forcePermanent }.count
        let allForced = forced == request.items.count
        let explain: String
        if allForced {
            explain = "These are already in the Trash, so they'll be deleted permanently."
        } else if forced > 0 {
            explain = "Items move to the Trash so you can get them back. The \(forced) already in the Trash will be deleted permanently."
        } else {
            explain = "Items move to the Trash so you can get them back. The space comes back when the Trash is emptied."
        }
        return VStack(alignment: .leading, spacing: 12) {
            Text(request.title).font(.system(size: 24, weight: .bold))
            Text("\(request.items.count) item\(request.items.count == 1 ? "" : "s") · \(fmt(total))").foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(request.items) { it in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(it.name).lineLimit(1).truncationMode(.middle)
                                Text(it.url.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            if let n = it.note { Text(n).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            Text(fmt(it.size)).monospacedDigit()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 240)
            Text(explain).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !allForced {
                Toggle("Delete permanently instead (frees space now, can't be undone)", isOn: $nav.permanent)
                    .disabled(nav.working)
            }
            if nav.working {
                ProgressView(value: nav.progress)
                Text(nav.label).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            HStack {
                Spacer()
                Button("Cancel") { nav.close() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(nav.working)
                Button(nav.permanent || allForced ? "Delete Permanently" : "Move to Trash") {
                    Task { await nav.run() }
                }
                .buttonStyle(MonoButtonStyle())
                .disabled(nav.working)
            }
        }
    }

    private func resultView(_ r: CleanResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(r.trashed == 0 ? "Freed \(fmt(r.freed))" : "Cleaned \(fmt(r.freed + r.trashed))")
                .font(.system(size: 24, weight: .bold))
            Text("\(r.count) item\(r.count == 1 ? "" : "s") removed.")
            if r.trashed > 0 {
                Text("\(fmt(r.trashed)) is in the Trash now. Empty the Trash, or clean the Trash category here, to get that space back.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !r.failures.isEmpty {
                DisclosureGroup("\(r.failures.count) couldn't be removed") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(r.failures, id: \.self) { f in
                                Text(f).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                }
            }
            HStack {
                Spacer()
                Button("Done") {
                    devices.refresh()
                    nav.close()
                }
                .buttonStyle(MonoButtonStyle())
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}
