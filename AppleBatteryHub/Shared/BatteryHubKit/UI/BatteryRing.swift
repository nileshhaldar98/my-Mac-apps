import SwiftUI
import WidgetKit

/// Apple Batteries-style colours: green normally, yellow in Low Power Mode,
/// red at 20% or below (unless charging), grey when unavailable.
public enum BatteryPalette {
    public static func ringColor(for d: DeviceBattery) -> Color {
        guard let level = d.level else { return .gray }
        if d.isCharging == true { return .green }
        if d.isLowPowerMode { return .yellow }
        if level <= 20 { return .red }
        return .green
    }

    /// Neutral grey track, like Apple's widget (not tinted by the ring colour).
    public static let trackColor = Color.primary.opacity(0.14)
}

/// The circular battery ring with the device glyph in the middle – the core visual of
/// Apple's Batteries widget, reused in every widget size and in both apps.
public struct BatteryRing: View {
    public let device: DeviceBattery
    /// Fixed stroke width; `nil` = Apple's proportion (≈8.5% of the ring's diameter).
    public var lineWidth: CGFloat?
    public var now: Date

    public init(device: DeviceBattery, lineWidth: CGFloat? = nil, now: Date = .now) {
        self.device = device
        self.lineWidth = lineWidth
        self.now = now
    }

    public var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let stroke = lineWidth ?? max(2, side * 0.085)
            ZStack {
                Circle()
                    .inset(by: stroke / 2)
                    .stroke(BatteryPalette.trackColor, lineWidth: stroke)

                Circle()
                    .inset(by: stroke / 2)
                    .trim(from: 0, to: device.fraction)
                    .stroke(BatteryPalette.ringColor(for: device),
                            style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()

                Image(systemName: device.kind.symbolName)
                    .symbolVariant(.fill)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: side * 0.34, weight: .regular))
                    .foregroundStyle(device.isAvailable ? Color.primary : Color.secondary)
                    .frame(width: side * 0.62, height: side * 0.62)
            }
            .frame(width: side, height: side)
            .overlay(alignment: .top) {
                if device.isCharging == true {
                    let bolt = max(9, stroke * 2.3)
                    ChargingBolt(size: bolt)
                        .offset(y: -bolt / 2 + stroke / 2)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(device.name), \(device.levelText)\(device.isCharging == true ? ", charging" : "")")
    }
}

/// The little bolt that sits on top of a ring while a device charges.
struct ChargingBolt: View {
    var size: CGFloat

    var body: some View {
        Image(systemName: "bolt.fill")
            .font(.system(size: size * 0.72, weight: .bold))
            .foregroundStyle(.green)
            .frame(width: size, height: size)
            .background(WidgetBackground().clipShape(Circle()))
            .widgetAccentable()
    }
}

/// Glyph + percentage text pair used under rings.
public struct PercentLabel: View {
    public let device: DeviceBattery
    public var font: Font

    public init(device: DeviceBattery, font: Font = .system(size: 16, weight: .medium)) {
        self.device = device
        self.font = font
    }

    public var body: some View {
        Text(device.levelText)
            .font(font)
            .monospacedDigit()
            .foregroundStyle(device.isAvailable ? Color.primary.opacity(0.88) : Color.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Background matching Apple's widgets: white in light mode, dark grey (#1C1C1E) in dark mode.
/// Also matches inset-grouped list rows, so the charging bolt cut-out blends in everywhere.
public struct WidgetBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    public init() {}

    public var body: some View {
        colorScheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.118) : Color.white
    }
}
