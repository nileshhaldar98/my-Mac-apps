#if os(iOS)
import ActivityKit
import Foundation

/// Live Activity (Lock Screen + Dynamic Island) showing every device in real time.
/// Unlike widgets, a Live Activity can be updated whenever the app gets new data
/// (e.g. the Mac pushing over Bluetooth), without WidgetKit's refresh budget.
public struct BatteryActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var devices: [DeviceBattery]
        public var updatedAt: Date

        public init(devices: [DeviceBattery], updatedAt: Date) {
            self.devices = devices
            self.updatedAt = updatedAt
        }
    }

    public init() {}
}
#endif
