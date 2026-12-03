import AppKit
import ServiceManagement
import SwiftUI

enum CallMode: String, CaseIterable {
    case keep = "Keep", softer = "Softer", mute = "Mute"
    var factor: Float { [.keep: 1, .softer: 0.35, .mute: 0][self]! }
}

final class AppModel: ObservableObject {
    static let shared = AppModel()

    let sound = SoundEngine()
    private let monitor = InputMonitor()
    private let defaults = UserDefaults.standard

    // Settings (persisted)
    @Published var enabled: Bool { didSet { save(enabled, "enabled"); push() } }
    @Published var profileID: String { didSet { save(profileID, "profile"); reload(demo: true) } }
    @Published var volume: Double { didSet { save(volume, "volume"); push() } }
    @Published var tone: Double { didSet { save(tone, "tone") } }  // reloaded when the slider is released
    @Published var spatial: Bool { didSet { save(spatial, "spatial"); push() } }
    @Published var keyRelease: Bool { didSet { save(keyRelease, "keyRelease"); push() } }
    @Published var mouseClicks: Bool { didSet { save(mouseClicks, "mouseClicks"); push() } }
    @Published var callMode: CallMode { didSet { save(callMode.rawValue, "callMode"); push() } }

    // Live state
    @Published private(set) var hasPermission = InputMonitor.hasPermission
    @Published private(set) var needsRelaunch = false
    @Published private(set) var onCall = false
    @Published private(set) var wpm = 0
    @Published private(set) var todayCount = 0

    private var keyTimes: [Date] = []
    private var ticks = 0

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Thock: launch at login failed: \(error)")
            }
        }
    }

    private init() {
        let d = UserDefaults.standard
        enabled = d.object(forKey: "enabled") as? Bool ?? true
        profileID = d.string(forKey: "profile") ?? "thock"
        volume = d.object(forKey: "volume") as? Double ?? 0.6
        tone = d.object(forKey: "tone") as? Double ?? 0
        spatial = d.object(forKey: "spatial") as? Bool ?? true
        keyRelease = d.object(forKey: "keyRelease") as? Bool ?? true
        mouseClicks = d.object(forKey: "mouseClicks") as? Bool ?? false
        callMode = CallMode(rawValue: d.string(forKey: "callMode") ?? "") ?? .softer
        if d.string(forKey: "countDate") == Self.today { todayCount = d.integer(forKey: "count") }

        push()
        reload(demo: false)

        monitor.handler = { [sound] event in
            switch event {
            case .key(let code, let down):
                sound.playKey(code: code, down: down)
                if down { DispatchQueue.main.async { AppModel.shared.countKey() } }
            case .mouse(let down, let x):
                sound.playMouse(down: down, x: x)
            case .hotkey:
                DispatchQueue.main.async { AppModel.shared.enabled.toggle() }
            }
        }
        if hasPermission { monitor.start() } else { InputMonitor.requestPermission() }

        let timer = Timer(timeInterval: 1, repeats: true) { _ in AppModel.shared.tick() }
        RunLoop.main.add(timer, forMode: .common)
    }

    func reload(demo: Bool) {
        sound.load(SwitchProfile.byID(profileID), tone: tone, then: demo ? { [sound] in sound.demo() } : nil)
    }

    func openInputMonitoringSettings() {
        InputMonitor.requestPermission()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    // MARK: - Private

    private func push() {
        var c = SoundEngine.Config()
        c.enabled = enabled
        c.volume = Float(volume)
        c.spatial = spatial
        c.keyRelease = keyRelease
        c.mouse = mouseClicks
        c.duck = onCall ? callMode.factor : 1
        sound.setConfig(c)
    }

    private func countKey() {
        keyTimes.append(Date())
        todayCount += 1
    }

    private func tick() {
        ticks += 1
        let now = Date()
        keyTimes.removeAll { now.timeIntervalSince($0) > 10 }
        let newWPM = keyTimes.count * 6 / 5  // chars in last 10s → words per minute
        if newWPM != wpm { wpm = newWPM }

        if defaults.string(forKey: "countDate") != Self.today {
            defaults.set(Self.today, forKey: "countDate")
            if ticks > 1 { todayCount = 0 }
        }
        if ticks % 5 == 0 { defaults.set(todayCount, forKey: "count") }

        if ticks % 2 == 0 {
            let call = CallDetector.micInUse()
            if call != onCall { onCall = call; push() }

            if !monitor.isRunning {
                hasPermission = InputMonitor.hasPermission
                if hasPermission { monitor.start() }
                needsRelaunch = hasPermission && !monitor.isRunning
            } else if needsRelaunch || !hasPermission {
                hasPermission = true
                needsRelaunch = false
            }
        }
    }

    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }

    private static var today: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}
