import Foundation

/// Decides which mapping (if any) answers a trigger, given the frontmost app.
/// The frontmost app's profile wins; anything it doesn't map falls back to Global.
public struct Matcher {
    public let config: AppConfig
    public let bundleID: String?

    public init(config: AppConfig, bundleID: String?) {
        self.config = config
        self.bundleID = bundleID
    }

    /// Profiles to search, highest priority first.
    public var activeProfiles: [Profile] {
        guard config.enabled else { return [] }
        var result: [Profile] = []
        if let bundleID,
           let app = config.profiles.first(where: { $0.enabled && !$0.isGlobal && $0.matches(bundleID: bundleID) }) {
            result.append(app)
        }
        if let global = config.profiles.first(where: { $0.isGlobal && $0.enabled }) {
            result.append(global)
        }
        return result
    }

    public func mapping(for trigger: Trigger) -> Mapping? {
        for profile in activeProfiles {
            if let match = profile.mappings.first(where: { $0.enabled && $0.trigger == trigger }) {
                return match
            }
        }
        return nil
    }

    public struct ButtonInterest: Equatable {
        public var single = false
        public var double = false
        public var long = false
        public var gesture = false
        public var scrollWhileHeld = false
        public var any: Bool { single || double || long || gesture || scrollWhileHeld }
    }

    /// Everything mapped to a mouse button with these modifiers. If nothing is,
    /// the button's events are left alone entirely.
    public func interest(button: Int, modifiers: Modifiers) -> ButtonInterest {
        func has(_ kind: TriggerKind) -> Bool { mapping(for: Trigger(kind, modifiers: modifiers)) != nil }
        var interest = ButtonInterest()
        interest.single = has(.button(number: button, click: .single))
        interest.double = has(.button(number: button, click: .double))
        interest.long = has(.button(number: button, click: .long))
        interest.gesture = Direction.allCases.contains { has(.gesture(button: button, direction: $0)) }
        interest.scrollWhileHeld = Direction.allCases.contains { has(.scroll(direction: $0, holdingButton: button)) }
        return interest
    }

    /// Gesture direction for a pointer movement, or nil while still under the threshold.
    /// Screen coordinates: y grows downwards.
    public static func gestureDirection(dx: Double, dy: Double, threshold: Double) -> Direction? {
        guard max(abs(dx), abs(dy)) >= threshold else { return nil }
        if abs(dx) >= abs(dy) { return dx > 0 ? .right : .left }
        return dy > 0 ? .down : .up
    }

    /// Scroll direction from wheel deltas (positive vertical = up, positive horizontal = left).
    public static func scrollDirection(vertical: Double, horizontal: Double) -> Direction? {
        if vertical == 0 && horizontal == 0 { return nil }
        if abs(vertical) >= abs(horizontal) { return vertical > 0 ? .up : .down }
        return horizontal > 0 ? .left : .right
    }
}
