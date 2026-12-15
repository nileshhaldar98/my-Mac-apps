import Foundation

// MARK: - Modifiers

public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let command = Modifiers(rawValue: 1 << 0)
    public static let shift = Modifiers(rawValue: 1 << 1)
    public static let option = Modifiers(rawValue: 1 << 2)
    public static let control = Modifiers(rawValue: 1 << 3)
    public static let function = Modifiers(rawValue: 1 << 4)

    /// Display order used everywhere in the UI.
    public static let ordered: [(Modifiers, String)] = [
        (.function, "fn"), (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
    ]

    public var symbols: String {
        var out = ""
        for (flag, symbol) in Modifiers.ordered where contains(flag) {
            out += flag == .function ? "fn " : symbol
        }
        return out
    }
}

// MARK: - Triggers

public enum ClickType: String, Codable, CaseIterable, Sendable {
    case single, double, long

    public var label: String {
        switch self {
        case .single: return "Click"
        case .double: return "Double click"
        case .long: return "Long press"
        }
    }
}

public enum Direction: String, Codable, CaseIterable, Sendable {
    case up, down, left, right
    public var label: String { rawValue.capitalized }
}

public enum TriggerKind: Codable, Hashable, Sendable {
    /// Mouse button, 1-based: 1 left, 2 right, 3 middle, 4 back, 5 forward, 6+ extra.
    case button(number: Int, click: ClickType)
    /// Scroll wheel, optionally only while a mouse button is held down.
    case scroll(direction: Direction, holdingButton: Int?)
    /// Hold a mouse button and drag in a direction.
    case gesture(button: Int, direction: Direction)
}

public struct Trigger: Codable, Hashable, Sendable, CustomStringConvertible {
    public var kind: TriggerKind
    public var modifiers: Modifiers

    public init(_ kind: TriggerKind, modifiers: Modifiers = []) {
        self.kind = kind
        self.modifiers = modifiers
    }

    public var description: String {
        let mods = modifiers.isEmpty ? "" : modifiers.symbols + " + "
        switch kind {
        case let .button(number, click):
            return "\(mods)Button \(number) · \(click.label)"
        case let .scroll(direction, holding):
            if let holding {
                return "\(mods)Hold Button \(holding) + Scroll \(direction.label)"
            }
            return "\(mods)Scroll \(direction.label)"
        case let .gesture(button, direction):
            return "\(mods)Hold Button \(button) + Drag \(direction.label)"
        }
    }
}

// MARK: - Actions

public struct Shortcut: Codable, Hashable, Sendable, CustomStringConvertible {
    public var keyCode: UInt16
    public var modifiers: Modifiers

    public init(_ keyCode: UInt16, _ modifiers: Modifiers = []) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var description: String { modifiers.symbols + KeyCodes.name(for: keyCode) }
}

public struct SequenceStep: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var shortcut: Shortcut
    /// Wait after this step, in milliseconds.
    public var delayMs: Int

    public init(id: UUID = UUID(), shortcut: Shortcut, delayMs: Int = 50) {
        self.id = id
        self.shortcut = shortcut
        self.delayMs = delayMs
    }
}

public enum BuiltinAction: String, Codable, CaseIterable, Sendable {
    case undo, redo, cut, copy, paste, selectAll, playPause, volumeUp, volumeDown, mute

    public var label: String {
        switch self {
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .cut: return "Cut"
        case .copy: return "Copy"
        case .paste: return "Paste"
        case .selectAll: return "Select All"
        case .playPause: return "Play / Pause (Space)"
        case .volumeUp: return "Volume Up"
        case .volumeDown: return "Volume Down"
        case .mute: return "Mute / Unmute"
        }
    }

    /// The shortcut a built-in sends, or nil when it is handled another way (volume).
    public var shortcut: Shortcut? {
        switch self {
        case .undo: return Shortcut(Key.z, .command)
        case .redo: return Shortcut(Key.z, [.command, .shift])
        case .cut: return Shortcut(Key.x, .command)
        case .copy: return Shortcut(Key.c, .command)
        case .paste: return Shortcut(Key.v, .command)
        case .selectAll: return Shortcut(Key.a, .command)
        case .playPause: return Shortcut(Key.space)
        case .volumeUp, .volumeDown, .mute: return nil
        }
    }
}

public enum Action: Codable, Hashable, Sendable, CustomStringConvertible {
    case shortcut(Shortcut)
    case sequence([SequenceStep])
    case text(String)
    /// App path, file path or URL.
    case open(String)
    case shell(String)
    case appleScript(String)
    case builtin(BuiltinAction)
    /// Let the original mouse event through untouched.
    case passThrough

    public var description: String {
        switch self {
        case let .shortcut(s): return s.description
        case let .sequence(steps):
            return steps.isEmpty ? "Empty sequence" : steps.map(\.shortcut.description).joined(separator: " → ")
        case let .text(t): return "Type “\(t.prefix(30))”"
        case let .open(target): return "Open \((target as NSString).lastPathComponent)"
        case let .shell(cmd): return "Shell: \(cmd.prefix(30))"
        case let .appleScript(src): return "AppleScript: \(src.prefix(24))"
        case let .builtin(b): return b.label
        case .passThrough: return "Pass through"
        }
    }
}

// MARK: - Mappings & profiles

public struct Mapping: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var enabled: Bool
    public var trigger: Trigger
    public var action: Action

    public init(id: UUID = UUID(), name: String = "", enabled: Bool = true, trigger: Trigger, action: Action) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.trigger = trigger
        self.action = action
    }
}

public struct Profile: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// nil = the Global profile. Otherwise a bundle identifier, matched as a prefix
    /// so "com.adobe.PremierePro" covers every Premiere version.
    public var bundleID: String?
    public var enabled: Bool
    public var mappings: [Mapping]

    public init(id: UUID = UUID(), name: String, bundleID: String?, enabled: Bool = true, mappings: [Mapping] = []) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.enabled = enabled
        self.mappings = mappings
    }

    public var isGlobal: Bool { bundleID == nil }

    public func matches(bundleID other: String) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        return other == bundleID || other.hasPrefix(bundleID)
    }
}

// MARK: - Whole configuration

public struct AppConfig: Codable, Hashable, Sendable {
    public var schemaVersion: Int
    public var enabled: Bool
    public var longPressMs: Int
    public var doubleClickMs: Int
    /// Pixels the pointer must travel before a drag counts as a gesture.
    public var gestureThreshold: Double
    /// Scroll distance (in lines) that fires one scroll action.
    public var scrollStep: Double
    /// Pause between key down and key up of synthetic shortcuts.
    public var keyDelayMs: Int
    public var profiles: [Profile]

    public init(
        enabled: Bool = true,
        longPressMs: Int = 450,
        doubleClickMs: Int = 250,
        gestureThreshold: Double = 60,
        scrollStep: Double = 1,
        keyDelayMs: Int = 8,
        profiles: [Profile] = [Profile(name: "Global", bundleID: nil)]
    ) {
        schemaVersion = ConfigCodec.currentVersion
        self.enabled = enabled
        self.longPressMs = longPressMs
        self.doubleClickMs = doubleClickMs
        self.gestureThreshold = gestureThreshold
        self.scrollStep = scrollStep
        self.keyDelayMs = keyDelayMs
        self.profiles = profiles
    }

    // Every field falls back to a default, so files written by older versions still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppConfig()
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? defaults.enabled
        longPressMs = try c.decodeIfPresent(Int.self, forKey: .longPressMs) ?? defaults.longPressMs
        doubleClickMs = try c.decodeIfPresent(Int.self, forKey: .doubleClickMs) ?? defaults.doubleClickMs
        gestureThreshold = try c.decodeIfPresent(Double.self, forKey: .gestureThreshold) ?? defaults.gestureThreshold
        scrollStep = try c.decodeIfPresent(Double.self, forKey: .scrollStep) ?? defaults.scrollStep
        keyDelayMs = try c.decodeIfPresent(Int.self, forKey: .keyDelayMs) ?? defaults.keyDelayMs
        profiles = try c.decodeIfPresent([Profile].self, forKey: .profiles) ?? defaults.profiles
    }

    /// Makes sure exactly one Global profile exists and it comes first.
    public mutating func normalize() {
        let globals = profiles.filter(\.isGlobal)
        let apps = profiles.filter { !$0.isGlobal }
        var global = globals.first ?? Profile(name: "Global", bundleID: nil)
        for extra in globals.dropFirst() { global.mappings += extra.mappings }
        profiles = [global] + apps
    }
}
