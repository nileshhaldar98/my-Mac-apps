import Foundation
import IOKit.ps

/// MacBook battery via the public IOKit Power Sources API (IOPowerSources.h).
struct MacPowerReading: Equatable {
    var level: Int?
    var isCharging: Bool
    var isOnAC: Bool
    var isCharged: Bool
    var hasBattery: Bool
}

enum MacPowerSource {
    static func read() -> MacPowerReading {
        var reading = MacPowerReading(level: nil, isCharging: false, isOnAC: false, isCharged: false, hasBattery: false)
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return reading
        }
        for source in list {
            guard let unmanaged = IOPSGetPowerSourceDescription(blob, source),
                  let desc = unmanaged.takeUnretainedValue() as NSDictionary as? [String: Any],
                  (desc["Type"] as? String) == "InternalBattery" else { continue }

            reading.hasBattery = true
            if let current = desc["Current Capacity"] as? Int {
                let max = (desc["Max Capacity"] as? Int).flatMap { $0 > 0 ? $0 : nil } ?? 100
                reading.level = Int((Double(current) / Double(max) * 100).rounded())
            }
            reading.isCharging = desc["Is Charging"] as? Bool ?? false
            reading.isCharged = desc["Is Charged"] as? Bool ?? false
            reading.isOnAC = (desc["Power Source State"] as? String) == "AC Power"
            break
        }
        return reading
    }
}

/// Event-driven updates: macOS calls us when the power source changes,
/// so there is no polling loop for the MacBook's own battery.
final class PowerSourceObserver {
    private var source: CFRunLoopSource?
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            Unmanaged<PowerSourceObserver>.fromOpaque(context).takeUnretainedValue().onChange()
        }
        if let src = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
            source = src
        }
    }

    deinit {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }
}
