import ActivityKit
import Foundation
import BatteryHubKit

/// Starts (when the app is open) and updates (any time, incl. background Bluetooth wake-ups)
/// the Battery Hub Live Activity on the Lock Screen and in the Dynamic Island.
@MainActor
enum LiveBatteryActivity {
    private static var lastFingerprint: String?

    static var isEnabled: Bool {
        get { AppGroup.defaults.object(forKey: "liveActivityEnabled") as? Bool ?? true }
        set {
            AppGroup.defaults.set(newValue, forKey: "liveActivityEnabled")
            if !newValue { endAll() }
        }
    }

    /// - Parameter canStart: true only while the app is in the foreground (iOS rule).
    static func show(_ devices: [DeviceBattery], canStart: Bool) {
        guard isEnabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let shown = Array(devices.filter(\.isAvailable).prefix(6))
        guard !shown.isEmpty else { return }
        let fingerprint = shown.displayFingerprint
        let current = Activity<BatteryActivityAttributes>.activities.first { $0.activityState == .active }

        if current != nil, fingerprint == lastFingerprint { return }
        lastFingerprint = fingerprint

        let content = ActivityContent(
            state: BatteryActivityAttributes.ContentState(devices: shown, updatedAt: .now),
            staleDate: Date.now.addingTimeInterval(10 * 60))

        if let current {
            Task { await current.update(content) }
        } else if canStart {
            _ = try? Activity.request(attributes: BatteryActivityAttributes(), content: content, pushType: nil)
        }
    }

    static func endAll() {
        for activity in Activity<BatteryActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        lastFingerprint = nil
    }
}
