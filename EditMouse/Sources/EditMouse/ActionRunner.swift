import AppKit
import CoreGraphics
import EditMouseCore

/// Marker stamped on every event EditMouse posts, so its own event tap ignores them.
let syntheticEventMarker: Int64 = 0x4544_4D53 // "EDMS"

/// Performs actions off the event-tap thread.
final class ActionRunner {
    private let queue = DispatchQueue(label: "EditMouse.actions", qos: .userInteractive)
    var keyDelayMs: () -> Int = { 8 }

    func run(_ action: Action) {
        queue.async { [weak self] in self?.perform(action) }
    }

    private func perform(_ action: Action) {
        switch action {
        case let .shortcut(shortcut):
            post(shortcut)
        case let .sequence(steps):
            for step in steps {
                post(step.shortcut)
                if step.delayMs > 0 { usleep(useconds_t(step.delayMs) * 1000) }
            }
        case let .text(text):
            type(text)
        case let .open(target):
            DispatchQueue.main.async { Self.open(target) }
        case let .shell(command):
            launch("/bin/zsh", ["-lc", command])
        case let .appleScript(source):
            launch("/usr/bin/osascript", ["-e", source])
        case let .builtin(builtin):
            if let shortcut = builtin.shortcut {
                post(shortcut)
            } else {
                runVolume(builtin)
            }
        case .passThrough:
            break
        }
    }

    // MARK: Keyboard

    static func cgFlags(_ modifiers: Modifiers) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.function) { flags.insert(.maskSecondaryFn) }
        return flags
    }

    private func post(_ shortcut: Shortcut) {
        // Private state: physically held keys (e.g. the Shift of a Shift+Button trigger)
        // must not leak into the shortcut we send.
        let source = CGEventSource(stateID: .privateState)
        let flags = Self.cgFlags(shortcut.modifiers)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: false)
        else { return }
        for event in [down, up] {
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        }
        down.post(tap: .cghidEventTap)
        let delay = max(0, keyDelayMs())
        if delay > 0 { usleep(useconds_t(delay) * 1000) }
        up.post(tap: .cghidEventTap)
    }

    private func type(_ text: String) {
        let source = CGEventSource(stateID: .privateState)
        let units = Array(text.utf16)
        var index = 0
        while index < units.count {
            let chunk = Array(units[index ..< min(index + 16, units.count)])
            index += chunk.count
            for keyDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: keyDown) else { continue }
                event.flags = []
                event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
                event.post(tap: .cghidEventTap)
            }
            usleep(2000)
        }
    }

    // MARK: Other actions

    private static func open(_ target: String) {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed.contains("://"), let url = URL(string: trimmed) {
            NSWorkspace.shared.open(url)
        } else {
            let path = (trimmed as NSString).expandingTildeInPath
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }

    private func launch(_ executable: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { NSLog("EditMouse: could not run \(executable): \(error)") }
    }

    private func runVolume(_ builtin: BuiltinAction) {
        let script: String
        switch builtin {
        case .volumeUp: script = "set volume output volume ((output volume of (get volume settings)) + 6)"
        case .volumeDown: script = "set volume output volume ((output volume of (get volume settings)) - 6)"
        case .mute: script = "set volume output muted (not (output muted of (get volume settings)))"
        default: return
        }
        launch("/usr/bin/osascript", ["-e", script])
    }
}
