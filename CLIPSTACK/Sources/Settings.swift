import Foundation
import AppKit
import Combine
import ServiceManagement

// MARK: - Theme

enum AppTheme: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

// MARK: - Shortcut

/// A global keyboard shortcut. `modifiers` uses Carbon modifier flags
/// (cmdKey = 1<<8, shiftKey = 1<<9, optionKey = 1<<11, controlKey = 1<<12).
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let carbonCommand: UInt32 = 1 << 8
    static let carbonShift: UInt32 = 1 << 9
    static let carbonOption: UInt32 = 1 << 11
    static let carbonControl: UInt32 = 1 << 12

    /// ⌘⇧V
    static let defaultOpen = Shortcut(keyCode: 9, modifiers: carbonCommand | carbonShift)
    /// ⌃⌥⌘P
    static let defaultPause = Shortcut(keyCode: 35, modifiers: carbonControl | carbonOption | carbonCommand)

    var display: String {
        var s = ""
        if modifiers & Shortcut.carbonControl != 0 { s += "⌃" }
        if modifiers & Shortcut.carbonOption != 0 { s += "⌥" }
        if modifiers & Shortcut.carbonShift != 0 { s += "⇧" }
        if modifiers & Shortcut.carbonCommand != 0 { s += "⌘" }
        return s + Shortcut.keyName(keyCode)
    }

    static func carbonFlags(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= carbonCommand }
        if flags.contains(.shift) { result |= carbonShift }
        if flags.contains(.option) { result |= carbonOption }
        if flags.contains(.control) { result |= carbonControl }
        return result
    }

    /// Shortcuts that macOS or standard editing already rely on (⌘ only).
    static let reservedCommandKeys: Set<UInt32> = [
        49, // Space (Spotlight)
        48, // Tab (App switcher)
        12, // Q
        4,  // H
        46, // M
        13, // W
        8,  // C
        9,  // V
        7,  // X
        6,  // Z
        0   // A
    ]

    var isReserved: Bool {
        modifiers == Shortcut.carbonCommand && Shortcut.reservedCommandKeys.contains(keyCode)
    }

    static func keyName(_ code: UInt32) -> String {
        keyNames[code] ?? "Key \(code)"
    }

    /// ANSI virtual key codes → display names. Every key appears exactly once.
    static let keyNames: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫", 53: "⎋",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
        105: "F13", 107: "F14", 109: "F10", 111: "F12", 113: "F15",
        115: "↖", 116: "⇞", 117: "⌦", 118: "F4", 119: "↘", 120: "F2", 121: "⇟", 122: "F1",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]
}

// MARK: - Settings

final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    /// Posted when either global shortcut changes.
    static let shortcutsChanged = Notification.Name("ClipStackShortcutsChanged")

    static let defaultExcluded: [String] = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.agilebits.onepassword-osx",
        "com.bitwarden.desktop",
        "com.lastpass.LastPass",
        "org.keepassxc.keepassxc",
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "com.dashlane.dashlanephonefinal"
    ]

    private enum Key {
        static let startMonitoring = "startMonitoring"
        static let keepRunning = "keepRunning"
        static let theme = "theme"
        static let maxItems = "maxItems"
        static let retentionDays = "retentionDays"
        static let preventDuplicates = "preventDuplicates"
        static let monitorImages = "monitorImages"
        static let monitorFiles = "monitorFiles"
        static let monitorUniversal = "monitorUniversalClipboard"
        static let sensitiveFilter = "sensitiveFilter"
        static let excluded = "excludedBundleIDs"
        static let openShortcut = "openShortcut"
        static let pauseShortcut = "pauseShortcut"
    }

    @Published var startMonitoring: Bool {
        didSet { UserDefaults.standard.set(startMonitoring, forKey: Key.startMonitoring) }
    }
    /// If false, closing the main window quits the app.
    @Published var keepRunning: Bool {
        didSet { UserDefaults.standard.set(keepRunning, forKey: Key.keepRunning) }
    }
    @Published var theme: AppTheme {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: Key.theme)
            applyTheme()
        }
    }
    /// 0 = unlimited
    @Published var maxItems: Int {
        didSet { UserDefaults.standard.set(maxItems, forKey: Key.maxItems) }
    }
    /// 0 = never delete automatically
    @Published var retentionDays: Int {
        didSet { UserDefaults.standard.set(retentionDays, forKey: Key.retentionDays) }
    }
    @Published var preventDuplicates: Bool {
        didSet { UserDefaults.standard.set(preventDuplicates, forKey: Key.preventDuplicates) }
    }
    @Published var monitorImages: Bool {
        didSet { UserDefaults.standard.set(monitorImages, forKey: Key.monitorImages) }
    }
    @Published var monitorFiles: Bool {
        didSet { UserDefaults.standard.set(monitorFiles, forKey: Key.monitorFiles) }
    }
    /// Save items that arrive from iPhone / iPad via Universal Clipboard.
    @Published var monitorUniversal: Bool {
        didSet { UserDefaults.standard.set(monitorUniversal, forKey: Key.monitorUniversal) }
    }
    @Published var sensitiveFilter: Bool {
        didSet { UserDefaults.standard.set(sensitiveFilter, forKey: Key.sensitiveFilter) }
    }
    @Published var excludedBundleIDs: [String] {
        didSet { UserDefaults.standard.set(excludedBundleIDs, forKey: Key.excluded) }
    }
    @Published var openShortcut: Shortcut {
        didSet {
            AppSettings.save(openShortcut, key: Key.openShortcut)
            NotificationCenter.default.post(name: AppSettings.shortcutsChanged, object: nil)
        }
    }
    @Published var pauseShortcut: Shortcut {
        didSet {
            AppSettings.save(pauseShortcut, key: Key.pauseShortcut)
            NotificationCenter.default.post(name: AppSettings.shortcutsChanged, object: nil)
        }
    }

    /// Session-only: monitoring paused. Not persisted.
    @Published var paused: Bool = false

    /// Mirrors SMAppService.mainApp.status.
    @Published var launchAtLogin: Bool = false
    @Published var launchStatusMessage: String = ""

    /// Set by the app delegate when a global shortcut could not be registered.
    @Published var shortcutIssue: String = ""

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            Key.startMonitoring: true,
            Key.keepRunning: true,
            Key.theme: AppTheme.system.rawValue,
            Key.maxItems: 1000,
            Key.retentionDays: 0,
            Key.preventDuplicates: true,
            Key.monitorImages: true,
            Key.monitorFiles: true,
            Key.monitorUniversal: true,
            Key.sensitiveFilter: true,
            Key.excluded: AppSettings.defaultExcluded
        ])

        startMonitoring = d.bool(forKey: Key.startMonitoring)
        keepRunning = d.bool(forKey: Key.keepRunning)
        theme = AppTheme(rawValue: d.string(forKey: Key.theme) ?? "") ?? .system
        maxItems = max(0, d.integer(forKey: Key.maxItems))
        retentionDays = max(0, d.integer(forKey: Key.retentionDays))
        preventDuplicates = d.bool(forKey: Key.preventDuplicates)
        monitorImages = d.bool(forKey: Key.monitorImages)
        monitorFiles = d.bool(forKey: Key.monitorFiles)
        monitorUniversal = d.bool(forKey: Key.monitorUniversal)
        sensitiveFilter = d.bool(forKey: Key.sensitiveFilter)
        excludedBundleIDs = d.stringArray(forKey: Key.excluded) ?? AppSettings.defaultExcluded
        openShortcut = AppSettings.load(key: Key.openShortcut) ?? Shortcut.defaultOpen
        pauseShortcut = AppSettings.load(key: Key.pauseShortcut) ?? Shortcut.defaultPause
    }

    private static func save(_ shortcut: Shortcut, key: String) {
        if let data = try? JSONEncoder().encode(shortcut) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func load(key: String) -> Shortcut? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Shortcut.self, from: data)
    }

    // MARK: Theme

    func applyTheme() {
        switch theme {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: Excluded apps

    func isExcluded(_ bundleID: String?) -> Bool {
        guard let bundleID = bundleID else { return false }
        return excludedBundleIDs.contains(bundleID)
    }

    func addExcluded(_ bundleID: String) {
        guard !bundleID.isEmpty, !excludedBundleIDs.contains(bundleID) else { return }
        excludedBundleIDs.append(bundleID)
    }

    func removeExcluded(_ bundleID: String) {
        excludedBundleIDs.removeAll { $0 == bundleID }
    }

    func restoreDefaultExclusions() {
        var list = excludedBundleIDs
        for id in AppSettings.defaultExcluded where !list.contains(id) { list.append(id) }
        excludedBundleIDs = list
    }

    // MARK: Launch at login

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchStatus()
        } catch {
            refreshLaunchStatus()
            launchStatusMessage = "Could not update Launch at Login: \(error.localizedDescription)"
        }
    }

    func refreshLaunchStatus() {
        switch SMAppService.mainApp.status {
        case .enabled:
            launchAtLogin = true
            launchStatusMessage = "CLIPSTACK opens automatically when you log in."
        case .requiresApproval:
            launchAtLogin = true
            launchStatusMessage = "Needs approval: System Settings › General › Login Items › allow CLIPSTACK."
        case .notRegistered:
            launchAtLogin = false
            launchStatusMessage = "CLIPSTACK will not open automatically at login."
        case .notFound:
            launchAtLogin = false
            launchStatusMessage = "Login item unavailable. Make sure CLIPSTACK is in /Applications (or ~/Applications)."
        @unknown default:
            launchAtLogin = false
            launchStatusMessage = ""
        }
    }
}
