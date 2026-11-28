import SwiftUI
import AppKit
import Combine
import BatteryHubKit

extension Notification.Name {
    static let bhShowDashboard = Notification.Name("BatteryHubShowDashboard")
}

/// Shows the dashboard window when the app is opened again from Finder / Launchpad / Spotlight
/// while it's already running (menu bar apps otherwise look like they "don't open").
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        LaunchContext.detect()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NotificationCenter.default.post(name: .bhShowDashboard, object: nil)
        return true
    }
}

/// Menu bar app (LSUIElement – no Dock icon) plus a dashboard window.
@main
struct BatteryHubMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = MacHubModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environmentObject(model)
        } label: {
            MenuBarLabel(device: model.menuBarDevice)
        }
        .menuBarExtraStyle(.window)

        Window("Battery Hub", id: "dashboard") {
            MenuContentView(showsMenuBarHint: true)
                .environmentObject(model)
        }
        .windowResizability(.contentSize)
    }
}

/// The menu bar label is always alive, so it also opens the dashboard window
/// on launch and whenever the app is re-opened.
private struct MenuBarLabel: View {
    let device: DeviceBattery?
    @Environment(\.openWindow) private var openWindow
    @State private var didLaunch = false

    var body: some View {
        Group {
            if let device, device.isAvailable {
                Text("\(Image(systemName: device.kind.symbolName)) \(device.levelText)")
                    .monospacedDigit()
            } else {
                Image(systemName: "battery.75percent")
            }
        }
        .onAppear {
            guard !didLaunch else { return }
            didLaunch = true
            // Don't pop a window at every login; do show it when the user opens the app.
            if !LaunchContext.launchedAtLogin { showDashboard() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .bhShowDashboard)) { _ in
            showDashboard()
        }
    }

    private func showDashboard() {
        openWindow(id: "dashboard")
        NSApp.activate()
    }
}

enum LaunchContext {
    /// True when macOS started us as a login item.
    private(set) static var launchedAtLogin = false

    static func detect() {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication) else { return }
        launchedAtLogin = event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
    }
}
