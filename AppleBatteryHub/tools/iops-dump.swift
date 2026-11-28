// Prints every power source macOS knows about (Mac battery + AirPods parts), read-only.
import Foundation
import IOKit.ps
let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
let list = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
for ps in list {
    if let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as NSDictionary? {
        print("----"); for (k, v) in d { print("\(k) = \(v)") }
    }
}
