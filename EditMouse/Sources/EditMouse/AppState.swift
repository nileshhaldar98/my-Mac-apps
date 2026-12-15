import AppKit
import ApplicationServices
import Combine
import EditMouseCore
import ServiceManagement

struct LogLine: Identifiable {
    let id = UUID()
    let time: Date
    let text: String
}

/// Kept apart from AppState so a stream of scroll events only redraws the Live Test panel.
final class LiveLog: ObservableObject {
    @Published private(set) var lines: [LogLine] = []
    var isVisible = false

    func add(_ text: String) {
        guard isVisible else { return }
        lines.insert(LogLine(time: Date(), text: text), at: 0)
        if lines.count > 200 { lines.removeLast(lines.count - 200) }
    }

    func clear() { lines.removeAll() }
}

/// Thread-safe copy of a value, for reads from the action queue.
final class Locked<Value> {
    private var value: Value
    private let lock = NSLock()
    init(_ value: Value) { self.value = value }
    func get() -> Value { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ newValue: Value) { lock.lock(); value = newValue; lock.unlock() }
}

final class AppState: ObservableObject {
    @Published var config: AppConfig {
        didSet {
            guard config != oldValue else { return }
            keyDelay.set(config.keyDelayMs)
            scheduleSave()
        }
    }
    @Published private(set) var trusted = AXIsProcessTrusted()
    @Published private(set) var tapRunning = false
    @Published private(set) var frontmostName = "—"
    @Published private(set) var frontmostBundleID: String?
    @Published var errorMessage: String?

    let liveLog = LiveLog()
    let runner = ActionRunner()
    let capture: InputCapture

    private let keyDelay: Locked<Int>
    private var saveWork: DispatchWorkItem?
    private var permissionTimer: Timer?
    private var activationObserver: NSObjectProtocol?

    static var configURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("EditMouse", isDirectory: true).appendingPathComponent("config.json")
    }

    init() {
        let (loaded, error) = Self.loadConfig()
        config = loaded
        errorMessage = error
        keyDelay = Locked(loaded.keyDelayMs)
        capture = InputCapture(runner: runner)

        runner.keyDelayMs = { [keyDelay] in keyDelay.get() }
        capture.configProvider = { [unowned self] in self.config }
        capture.onEvent = { [weak liveLog] text in liveLog?.add(text) }

        updateFrontmost(NSWorkspace.shared.frontmostApplication)
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.updateFrontmost(app)
        }

        refreshPermission()
        // First thing on a fresh install: macOS's own "allow access" prompt.
        if !trusted { requestPermission() }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refreshPermission()
        }
    }

    // MARK: Permission & event tap

    func refreshPermission() {
        var nowTrusted = AXIsProcessTrusted()
        #if DEBUG
        if ProcessInfo.processInfo.environment["EDITMOUSE_FAKE_UNTRUSTED"] != nil { nowTrusted = false }
        #endif
        if trusted != nowTrusted { trusted = nowTrusted }
        if nowTrusted, !capture.isRunning {
            if capture.start() { liveLog.add("Event tap started") }
        } else if !nowTrusted, capture.isRunning {
            capture.stop()
        }
        let running = capture.isRunning
        if tapRunning != running { tapRunning = running }
    }

    func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Frontmost app

    private func updateFrontmost(_ app: NSRunningApplication?) {
        frontmostName = app?.localizedName ?? "—"
        frontmostBundleID = app?.bundleIdentifier
        capture.bundleID = app?.bundleIdentifier
    }

    var activeProfileName: String {
        guard config.enabled else { return "Off" }
        return Matcher(config: config, bundleID: frontmostBundleID).activeProfiles.first?.name ?? "None"
    }

    // MARK: Profiles

    func addProfile(name: String, bundleID: String) -> UUID {
        if let existing = config.profiles.first(where: { $0.bundleID == bundleID }) { return existing.id }
        let profile = Profile(name: name, bundleID: bundleID)
        config.profiles.append(profile)
        return profile.id
    }

    func addPreset(_ preset: Profile) -> UUID {
        if let existing = config.profiles.first(where: { $0.bundleID == preset.bundleID }) { return existing.id }
        config.profiles.append(preset)
        return preset.id
    }

    func duplicateProfile(_ id: UUID) -> UUID? {
        guard let original = config.profiles.first(where: { $0.id == id }), !original.isGlobal else { return nil }
        var copy = original
        copy.id = UUID()
        copy.name += " copy"
        copy.enabled = false
        copy.mappings = copy.mappings.map { var m = $0; m.id = UUID(); return m }
        config.profiles.append(copy)
        return copy.id
    }

    func deleteProfile(_ id: UUID) {
        config.profiles.removeAll { $0.id == id && !$0.isGlobal }
    }

    func resetToPresets() {
        config = Presets.defaultConfig()
    }

    // MARK: Launch at login

    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            errorMessage = "Couldn't change Launch at Login: \(error.localizedDescription). Move EditMouse.app to /Applications and try again."
        }
        objectWillChange.send()
    }

    // MARK: Persistence

    private static func loadConfig() -> (AppConfig, String?) {
        let url = configURL
        guard let data = try? Data(contentsOf: url) else { return (Presets.defaultConfig(), nil) }
        do {
            return (try ConfigCodec.decode(data), nil)
        } catch {
            let backup = url.deletingLastPathComponent().appendingPathComponent("config-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: url, to: backup)
            return (Presets.defaultConfig(), "Your settings file couldn't be read (\(error.localizedDescription)). A copy was saved as \(backup.lastPathComponent) and the starter presets were loaded.")
        }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let snapshot = config
        let work = DispatchWorkItem { [weak self] in self?.write(snapshot, to: Self.configURL) }
        saveWork = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func write(_ config: AppConfig, to url: URL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try ConfigCodec.encode(config).write(to: url, options: .atomic)
        } catch {
            DispatchQueue.main.async { self.errorMessage = "Couldn't save settings: \(error.localizedDescription)" }
        }
    }

    func exportConfig(to url: URL) {
        write(config, to: url)
    }

    func importConfig(from url: URL) {
        do {
            config = try ConfigCodec.decode(Data(contentsOf: url))
        } catch {
            errorMessage = "Couldn't import \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }
}
