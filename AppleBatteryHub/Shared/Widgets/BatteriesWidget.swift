import WidgetKit
import SwiftUI
import BatteryHubKit
#if os(iOS)
import UIKit
#endif

// This file is compiled into BOTH widget extensions (iOS and macOS),
// so the Batteries widget is the same code and the same look on iPhone and Mac.

struct BatteriesEntry: TimelineEntry {
    let date: Date
    let devices: [DeviceBattery]
    let lastSync: Date?
}

struct BatteriesProvider: TimelineProvider {
    func placeholder(in context: Context) -> BatteriesEntry {
        BatteriesEntry(date: .now, devices: DeviceBattery.samples, lastSync: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (BatteriesEntry) -> Void) {
        let devices = liveDevices()
        let shown = (context.isPreview && devices.isEmpty) ? DeviceBattery.samples : devices
        completion(BatteriesEntry(date: .now, devices: shown, lastSync: BatteryStore.shared.lastSyncDate))
    }

    /// Widgets can't fetch on their own schedule cheaply, so the apps push new data and call
    /// `reloadAllTimelines()`. The timeline below only re-renders the "4m / 2h" ages every
    /// 5 minutes for an hour, which costs no refresh budget beyond one timeline.
    /// Asks iOS/macOS to come back for fresh data every 5 minutes (the system may space this out),
    /// so the widget never drifts far even when the app's own redraw requests are being rationed.
    func getTimeline(in context: Context, completion: @escaping (Timeline<BatteriesEntry>) -> Void) {
        let now = Date.now
        let entry = BatteriesEntry(date: now, devices: liveDevices(), lastSync: BatteryStore.shared.lastSyncDate)
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(5 * 60))))
    }

    /// Stored devices, with this iPhone's own battery read fresh at the moment the widget draws.
    private func liveDevices() -> [DeviceBattery] {
        let devices = BatteryStore.shared.allDevices()
        #if os(iOS)
        let read: () -> (Int, Bool?)? = {
            MainActor.assumeIsolated {
                let device = UIDevice.current
                device.isBatteryMonitoringEnabled = true
                guard device.batteryLevel >= 0 else { return nil }
                let charging: Bool?
                switch device.batteryState {
                case .charging, .full: charging = true
                case .unplugged:       charging = false
                default:               charging = nil
                }
                return (Int((device.batteryLevel * 100).rounded()), charging)
            }
        }
        let live = Thread.isMainThread ? read() : DispatchQueue.main.sync(execute: read)
        guard let live else { return devices }
        let (rounded, charging) = live
        let me = LocalIdentity.reporterID
        return devices.map { d in
            guard d.id == me else { return d }
            var updated = d
            // Keep an exact % (from Shortcuts / the Mac) when it agrees with iOS's 5% rounding.
            if let level = d.level, abs(level - rounded) <= 2 {} else { updated.level = rounded }
            updated.isCharging = charging
            updated.updatedAt = .now
            return updated
        }
        #else
        return devices
        #endif
    }
}

struct BatteriesWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BatteriesEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { WidgetBackground() }
    }

    @ViewBuilder
    private var content: some View {
        // Like Apple's widget, rings only show devices that have a reading.
        let available = entry.devices.filter(\.isAvailable)
        switch family {
        case .systemSmall:
            BatteriesSmallView(devices: available, now: entry.date)
        case .systemMedium:
            BatteriesMediumView(devices: available, now: entry.date)
        case .systemLarge:
            BatteriesLargeView(devices: entry.devices, now: entry.date, lastSync: entry.lastSync, maxRows: 5)
        #if os(iOS)
        case .accessoryCircular:
            BatteriesCircularView(device: available.first)
        case .accessoryRectangular:
            BatteriesRectangularView(devices: available, now: entry.date)
        case .accessoryInline:
            BatteriesInlineView(device: available.first, now: entry.date)
        #endif
        default:
            BatteriesMediumView(devices: available, now: entry.date)
        }
    }
}

struct BatteriesWidget: Widget {
    let kind = "BatteriesWidget"

    private var families: [WidgetFamily] {
        #if os(iOS)
        return [.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline]
        #else
        return [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BatteriesProvider()) { entry in
            BatteriesWidgetView(entry: entry)
        }
        .configurationDisplayName("Batteries")
        .description("Your Mac, iPhone, AirPods and other devices – with the time each was last updated.")
        .supportedFamilies(families)
    }
}

#if os(iOS)
/// A Lock Screen row holds two wide widgets. Put "1 of 2" and "2 of 2" side by side and
/// Battery Hub fills the whole row: three devices each, with bigger rings.
private func lockPart(_ entry: BatteriesEntry, part: Int) -> some View {
    let available = entry.devices.filter(\.isAvailable)
    let slice = part == 1 ? Array(available.prefix(3)) : Array(available.dropFirst(3).prefix(3))
    return BatteriesRectangularView(devices: slice, now: entry.date)
        .containerBackground(for: .widget) { Color.clear }
}

struct BatteriesLockPart1: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BatteriesLockPart1", provider: BatteriesProvider()) { entry in
            lockPart(entry, part: 1)
        }
        .configurationDisplayName("Batteries (1 of 2)")
        .description("First three devices. Add “2 of 2” next to it to fill the row.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct BatteriesLockPart2: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BatteriesLockPart2", provider: BatteriesProvider()) { entry in
            lockPart(entry, part: 2)
        }
        .configurationDisplayName("Batteries (2 of 2)")
        .description("The rest of your devices. Put it next to “1 of 2”.")
        .supportedFamilies([.accessoryRectangular])
    }
}
#endif

@main
struct BatteryHubWidgetBundle: WidgetBundle {
    var body: some Widget {
        BatteriesWidget()
        #if os(iOS)
        BatteriesLockPart1()
        BatteriesLockPart2()
        #endif
    }
}

#if DEBUG
#Preview("Medium", as: .systemMedium) {
    BatteriesWidget()
} timeline: {
    BatteriesEntry(date: .now, devices: DeviceBattery.samples, lastSync: .now)
}

#Preview("Large", as: .systemLarge) {
    BatteriesWidget()
} timeline: {
    BatteriesEntry(date: .now, devices: DeviceBattery.samples, lastSync: .now)
}
#endif
