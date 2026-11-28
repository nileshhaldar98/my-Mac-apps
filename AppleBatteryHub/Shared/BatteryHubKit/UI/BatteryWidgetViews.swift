import SwiftUI
import WidgetKit

// One set of views renders the widgets on BOTH iPhone and Mac, so they look identical.

/// Ring + percentage column, used in every widget size.
public struct RingColumn: View {
    public let device: DeviceBattery
    public let now: Date
    public var fontSize: CGFloat

    public init(device: DeviceBattery, now: Date, fontSize: CGFloat = 16) {
        self.device = device
        self.now = now
        self.fontSize = fontSize
    }

    /// Apple shows just the percentage. We add the age only when a reading is old,
    /// so nothing stale ever looks current.
    public var body: some View {
        VStack(spacing: fontSize * 0.5) {
            BatteryRing(device: device, now: now)
            PercentLabel(device: device, font: .system(size: fontSize, weight: .medium))
        }
    }
}

/// A row of rings that shares the width equally between however many devices there are,
/// so 2, 3, 5 or 6 devices all fit (like Apple's widget adapting to what's connected).
public struct AdaptiveRingRow: View {
    public let devices: [DeviceBattery]
    public let now: Date

    public init(devices: [DeviceBattery], now: Date) {
        self.devices = devices
        self.now = now
    }

    public var body: some View {
        let n = devices.count
        let spacing: CGFloat = n <= 4 ? 16 : (n == 5 ? 12 : 9)
        let font: CGFloat = n <= 4 ? 16 : (n == 5 ? 14 : 12.5)
        HStack(alignment: .top, spacing: spacing) {
            ForEach(devices) { d in
                RingColumn(device: d, now: now, fontSize: font)
                    .frame(maxWidth: .infinity)
            }
            // Keep Apple's 4-slot rhythm when fewer devices are connected.
            if n < 4 {
                ForEach(0..<(4 - n), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
            }
        }
    }
}

/// Small: up to four devices – one big ring, two side by side, or a 2×2 grid.
public struct BatteriesSmallView: View {
    public let devices: [DeviceBattery]
    public let now: Date

    public init(devices: [DeviceBattery], now: Date) {
        self.devices = devices
        self.now = now
    }

    public var body: some View {
        let shown = Array(devices.prefix(4))
        if shown.isEmpty {
            EmptyBatteriesView()
        } else if shown.count == 1, let d = shown.first {
            VStack(spacing: 8) {
                BatteryRing(device: d, now: now)
                    .padding(.horizontal, 14)
                PercentLabel(device: d, font: .system(size: 22, weight: .medium))
            }
        } else if shown.count == 2 {
            HStack(alignment: .top, spacing: 14) {
                ForEach(shown) { d in RingColumn(device: d, now: now) }
            }
            .padding(.vertical, 10)
        } else {
            Grid(horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    ForEach(shown.prefix(2)) { d in RingColumn(device: d, now: now, fontSize: 12) }
                }
                GridRow {
                    ForEach(shown.dropFirst(2)) { d in RingColumn(device: d, now: now, fontSize: 12) }
                    if shown.count == 3 { Color.clear }
                }
            }
        }
    }
}

/// Medium: every connected device in one row (up to six), spaced to fit.
public struct BatteriesMediumView: View {
    public let devices: [DeviceBattery]
    public let now: Date

    public init(devices: [DeviceBattery], now: Date) {
        self.devices = devices
        self.now = now
    }

    public var body: some View {
        let shown = Array(devices.prefix(6))
        if shown.isEmpty {
            EmptyBatteriesView()
        } else {
            AdaptiveRingRow(devices: shown, now: now)
                .padding(.vertical, shown.count > 4 ? 12 : 6)
        }
    }
}

/// Large (iPhone) / Expanded (Mac): every device as a list row.
public struct BatteriesLargeView: View {
    public let devices: [DeviceBattery]
    public let now: Date
    public let lastSync: Date?
    public var maxRows: Int

    public init(devices: [DeviceBattery], now: Date, lastSync: Date?, maxRows: Int = 5) {
        self.devices = devices
        self.now = now
        self.lastSync = lastSync
        self.maxRows = maxRows
    }

    public var body: some View {
        if devices.isEmpty {
            EmptyBatteriesView()
        } else {
            VStack(alignment: .leading, spacing: 0) {
                AdaptiveRingRow(devices: Array(devices.filter(\.isAvailable).prefix(6)), now: now)
                    .frame(height: 78)
                    .padding(.bottom, 8)

                ForEach(Array(devices.prefix(maxRows).enumerated()), id: \.element.id) { index, d in
                    if index > 0 { Divider().padding(.leading, 34) }
                    DeviceRow(device: d, now: now, compact: true)
                        .padding(.vertical, 5)
                }

                Spacer(minLength: 0)
            }
        }
    }
}

/// Row used by the Large widget and both apps.
public struct DeviceRow: View {
    public let device: DeviceBattery
    public let now: Date
    public var compact: Bool

    public init(device: DeviceBattery, now: Date, compact: Bool = false) {
        self.device = device
        self.now = now
        self.compact = compact
    }

    public var body: some View {
        HStack(spacing: compact ? 10 : 14) {
            BatteryRing(device: device, lineWidth: compact ? 2.5 : 4.5, now: now)
                .frame(width: compact ? 24 : 44, height: compact ? 24 : 44)

            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .font(compact ? Font.system(size: 13, weight: .medium) : Font.body.weight(.medium))
                    .lineLimit(1)
                Text(subtitle)
                    .font(compact ? Font.system(size: 10) : Font.caption)
                    .foregroundStyle(device.freshness(at: now) == .stale ? Color.orange : Color.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 3) {
                if device.isCharging == true {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: compact ? 9 : 12, weight: .bold))
                        .foregroundStyle(.green)
                }
                PercentLabel(device: device, font: compact ? Font.system(size: 14, weight: .semibold) : Font.title3.weight(.semibold))
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let status = device.statusText { parts.append(status) }
        if let detail = device.detail, device.isAvailable { parts.append(detail) }
        if device.isAvailable && !compact { parts.append(device.longAge(at: now)) }
        return parts.joined(separator: " · ")
    }
}

public struct SyncFooter: View {
    public let lastSync: Date?
    public let now: Date

    public init(lastSync: Date?, now: Date) {
        self.lastSync = lastSync
        self.now = now
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.triangle.2.circlepath")
            if let lastSync {
                Text("Synced \(lastSync.formatted(date: Calendar.current.isDate(lastSync, inSameDayAs: now) ? .omitted : .abbreviated, time: .shortened))")
            } else {
                Text("Not synced yet")
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.secondary)
    }
}

public struct EmptyBatteriesView: View {
    public init() {}

    public var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "battery.0percent")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("Open Battery Hub to start syncing")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Lock Screen (iOS)

#if os(iOS)
/// Circular Lock Screen widget: capacity gauge with the device glyph, like Apple's.
public struct BatteriesCircularView: View {
    public let device: DeviceBattery?

    public init(device: DeviceBattery?) { self.device = device }

    public var body: some View {
        if let d = device {
            Gauge(value: d.fraction) {
                Image(systemName: d.kind.symbolName)
            } currentValueLabel: {
                Image(systemName: d.kind.symbolName)
                    .font(.system(size: 15))
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .overlay(alignment: .top) {
                if d.isCharging == true {
                    Image(systemName: "bolt.fill").font(.system(size: 8, weight: .bold)).offset(y: -2)
                }
            }
            .widgetAccentable()
        } else {
            Gauge(value: 0) { Image(systemName: "battery.0percent") }
                .gaugeStyle(.accessoryCircularCapacity)
        }
    }
}

/// Rectangular Lock Screen widget: every device (up to five) as small rings with percentages.
public struct BatteriesRectangularView: View {
    public let devices: [DeviceBattery]
    public let now: Date

    public init(devices: [DeviceBattery], now: Date) {
        self.devices = devices
        self.now = now
    }

    public var body: some View {
        let shown = Array(devices.prefix(5))
        let scale: CGFloat = shown.count > 4 ? 0.52 : (shown.count > 3 ? 0.6 : 0.72)
        HStack(spacing: 2) {
            ForEach(shown) { d in
                VStack(spacing: 1) {
                    Gauge(value: d.fraction) {
                        Image(systemName: d.kind.symbolName)
                    } currentValueLabel: {
                        Image(systemName: d.kind.symbolName).font(.system(size: 11))
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .scaleEffect(scale)
                    .frame(width: 58 * scale, height: 58 * scale)
                    Text(d.levelText)
                        .font(.system(size: shown.count > 4 ? 9 : 11, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .widgetAccentable()
    }
}

/// Inline Lock Screen widget: "MacBook 85% · 4m".
public struct BatteriesInlineView: View {
    public let device: DeviceBattery?
    public let now: Date

    public init(device: DeviceBattery?, now: Date) {
        self.device = device
        self.now = now
    }

    public var body: some View {
        if let d = device {
            Label(d.levelText, systemImage: d.kind.symbolName)
        } else {
            Label("Battery Hub", systemImage: "battery.50percent")
        }
    }
}
#endif

// MARK: - Samples for previews & placeholders

public extension DeviceBattery {
    static let samples: [DeviceBattery] = [
        DeviceBattery(id: "s-mac", name: "MacBook Air", kind: .mac, level: 85, isCharging: false, reportedBy: "sample"),
        DeviceBattery(id: "s-iphone", name: "iPhone", kind: .iPhone, level: 72, isCharging: true, reportedBy: "sample"),
        DeviceBattery(id: "s-airpods", name: "AirPods Pro", kind: .airPods, level: 65, isCharging: false,
                      reportedBy: "sample", detail: "L 65% · R 68%"),
        DeviceBattery(id: "s-watch", name: "Apple Watch", kind: .appleWatch, level: 90, isCharging: false, reportedBy: "sample"),
        DeviceBattery(id: "s-ipad", name: "iPad", kind: .iPad, level: 48, isCharging: false, isLowPowerMode: true, reportedBy: "sample"),
    ]
}
