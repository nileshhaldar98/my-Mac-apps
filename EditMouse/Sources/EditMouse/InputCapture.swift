import AppKit
import CoreGraphics
import EditMouseCore

/// Owns the CGEventTap and turns raw mouse events into triggers.
/// Runs on the main run loop; the callback stays cheap (no UI work, no disk I/O):
/// actions go to ActionRunner's queue and UI updates are dispatched async.
final class InputCapture {
    var configProvider: () -> AppConfig = { AppConfig() }
    /// Raw event descriptions for the Live Test panel.
    var onEvent: ((String) -> Void)?
    /// Set by the UI's "Detect" button: the next extra-button press is reported here and swallowed.
    var captureButton: ((Int) -> Void)?
    /// Frontmost app's bundle id, kept current by AppState.
    var bundleID: String?

    let runner: ActionRunner

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private struct Press {
        let button: Int
        let modifiers: Modifiers
        let start: CGPoint
        var gestureFired = false
        var longFired = false
        var scrolled = false
    }

    private var press: Press?
    private var longPressWork: DispatchWorkItem?
    private var pendingSingle: (button: Int, modifiers: Modifiers, work: DispatchWorkItem)?
    private var swallowUpForButton: Int?
    private var scrollKey: Trigger?
    private var scrollAccumulated: Double = 0

    init(runner: ActionRunner) {
        self.runner = runner
    }

    var isRunning: Bool {
        guard let tap else { return false }
        return CGEvent.tapIsEnabled(tap: tap)
    }

    // MARK: Lifecycle

    @discardableResult
    func start() -> Bool {
        if isRunning { return true }
        stop()
        let types: [CGEventType] = [.otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: inputCaptureCallback,
            userInfo: refcon
        ) else {
            return false
        }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        runLoopSource = nil
        resetState()
    }

    private func resetState() {
        press = nil
        longPressWork?.cancel()
        longPressWork = nil
        pendingSingle?.work.cancel()
        pendingSingle = nil
        swallowUpForButton = nil
        scrollKey = nil
        scrollAccumulated = 0
    }

    // MARK: Event handling

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let passThrough = Unmanaged.passUnretained(event)

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // The system turns slow taps off; switch it straight back on.
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            resetState()
            report("Event tap was paused by macOS and has been re-enabled")
            return passThrough
        }
        if event.getIntegerValueField(.eventSourceUserData) == syntheticEventMarker {
            return passThrough
        }

        let modifiers = Self.modifiers(from: event.flags)
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber)) + 1

        switch type {
        case .otherMouseDown:
            return mouseDown(button: button, modifiers: modifiers, event: event)
        case .otherMouseDragged:
            return mouseDragged(button: button, event: event)
        case .otherMouseUp:
            return mouseUp(button: button, event: event)
        case .scrollWheel:
            return scroll(event: event, modifiers: modifiers)
        default:
            return passThrough
        }
    }

    private func matcher() -> Matcher {
        Matcher(config: configProvider(), bundleID: bundleID)
    }

    private func mouseDown(button: Int, modifiers: Modifiers, event: CGEvent) -> Unmanaged<CGEvent>? {
        report("Button \(button) down\(modifiers.isEmpty ? "" : " with \(modifiers.symbols)")")

        if let capture = captureButton {
            captureButton = nil
            swallowUpForButton = button
            DispatchQueue.main.async { capture(button) }
            return nil
        }

        let matcher = matcher()
        let interest = matcher.interest(button: button, modifiers: modifiers)
        guard interest.any else { return Unmanaged.passUnretained(event) }

        press = Press(button: button, modifiers: modifiers, start: event.location)

        if interest.long {
            let delay = configProvider().longPressMs
            let work = DispatchWorkItem { [weak self] in self?.longPressElapsed(button: button) }
            longPressWork?.cancel()
            longPressWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay), execute: work)
        }
        return nil
    }

    private func longPressElapsed(button: Int) {
        guard var current = press, current.button == button,
              !current.gestureFired, !current.scrolled else { return }
        let trigger = Trigger(.button(number: button, click: .long), modifiers: current.modifiers)
        if let mapping = matcher().mapping(for: trigger) {
            current.longFired = true
            press = current
            fire(mapping, trigger)
        }
    }

    private func mouseDragged(button: Int, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard var current = press, current.button == button else { return Unmanaged.passUnretained(event) }
        if !current.gestureFired, !current.longFired {
            let location = event.location
            let threshold = configProvider().gestureThreshold
            if let direction = Matcher.gestureDirection(
                dx: location.x - current.start.x, dy: location.y - current.start.y, threshold: threshold
            ) {
                let trigger = Trigger(.gesture(button: button, direction: direction), modifiers: current.modifiers)
                report("Gesture: Button \(button) drag \(direction.label)")
                if let mapping = matcher().mapping(for: trigger) {
                    current.gestureFired = true
                    longPressWork?.cancel()
                    fire(mapping, trigger)
                }
            }
        }
        press = current
        return nil
    }

    private func mouseUp(button: Int, event: CGEvent) -> Unmanaged<CGEvent>? {
        if swallowUpForButton == button {
            swallowUpForButton = nil
            return nil
        }
        guard let current = press, current.button == button else { return Unmanaged.passUnretained(event) }
        press = nil
        longPressWork?.cancel()
        longPressWork = nil
        report("Button \(button) up")
        if current.gestureFired || current.longFired || current.scrolled { return nil }
        click(button: button, modifiers: current.modifiers)
        return nil
    }

    private func click(button: Int, modifiers: Modifiers) {
        let matcher = matcher()
        let doubleTrigger = Trigger(.button(number: button, click: .double), modifiers: modifiers)
        let doubleMapping = matcher.mapping(for: doubleTrigger)

        if let pending = pendingSingle, pending.button == button, pending.modifiers == modifiers, let doubleMapping {
            pending.work.cancel()
            pendingSingle = nil
            fire(doubleMapping, doubleTrigger)
            return
        }
        if doubleMapping != nil {
            // Wait to see whether a second click follows.
            let work = DispatchWorkItem { [weak self] in
                self?.pendingSingle = nil
                self?.singleClick(button: button, modifiers: modifiers)
            }
            pendingSingle?.work.cancel()
            pendingSingle = (button, modifiers, work)
            let delay = configProvider().doubleClickMs
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay), execute: work)
        } else {
            singleClick(button: button, modifiers: modifiers)
        }
    }

    private func singleClick(button: Int, modifiers: Modifiers) {
        let trigger = Trigger(.button(number: button, click: .single), modifiers: modifiers)
        if let mapping = matcher().mapping(for: trigger), mapping.action != .passThrough {
            fire(mapping, trigger)
        } else {
            // Nothing claims a plain click: give the app its original click back.
            replayClick(button: button)
        }
    }

    private func scroll(event: CGEvent, modifiers: Modifiers) -> Unmanaged<CGEvent>? {
        let vertical = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let horizontal = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
        guard let direction = Matcher.scrollDirection(vertical: vertical, horizontal: horizontal) else {
            return Unmanaged.passUnretained(event)
        }
        let held = press?.button
        let trigger = Trigger(.scroll(direction: direction, holdingButton: held), modifiers: modifiers)
        report(String(format: "Scroll %@ (v %.2f, h %.2f)%@", direction.label, vertical, horizontal,
                      held.map { " holding Button \($0)" } ?? ""))

        guard let mapping = matcher().mapping(for: trigger), mapping.action != .passThrough else {
            return Unmanaged.passUnretained(event)
        }
        if held != nil {
            press?.scrolled = true
            longPressWork?.cancel()
        }
        if scrollKey != trigger {
            scrollKey = trigger
            scrollAccumulated = 0
        }
        scrollAccumulated += max(abs(vertical), abs(horizontal))
        let step = max(0.1, configProvider().scrollStep)
        if scrollAccumulated >= step {
            scrollAccumulated = 0
            fire(mapping, trigger)
        }
        return nil
    }

    // MARK: Helpers

    private func fire(_ mapping: Mapping, _ trigger: Trigger) {
        let label = mapping.name.isEmpty ? mapping.action.description : mapping.name
        report("→ \(trigger) ⇒ \(label)")
        if mapping.action == .passThrough { return }
        runner.run(mapping.action)
    }

    private func replayClick(button: Int) {
        let location = CGEvent(source: nil)?.location ?? .zero
        let source = CGEventSource(stateID: .hidSystemState)
        for type in [CGEventType.otherMouseDown, .otherMouseUp] {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                      mouseCursorPosition: location, mouseButton: .center) else { continue }
            event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button - 1))
            event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            event.post(tap: .cghidEventTap)
        }
    }

    private func report(_ text: String) {
        guard let onEvent else { return }
        DispatchQueue.main.async { onEvent(text) }
    }

    static func modifiers(from flags: CGEventFlags) -> Modifiers {
        var modifiers: Modifiers = []
        if flags.contains(.maskCommand) { modifiers.insert(.command) }
        if flags.contains(.maskShift) { modifiers.insert(.shift) }
        if flags.contains(.maskAlternate) { modifiers.insert(.option) }
        if flags.contains(.maskControl) { modifiers.insert(.control) }
        if flags.contains(.maskSecondaryFn) { modifiers.insert(.function) }
        return modifiers
    }
}

private func inputCaptureCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let capture = Unmanaged<InputCapture>.fromOpaque(refcon).takeUnretainedValue()
    return capture.handle(type: type, event: event)
}
