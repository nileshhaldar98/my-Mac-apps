import SwiftUI
import UIKit
import BackgroundTasks
import BatteryHubKit

/// Starts the Bluetooth link at launch – including silent background launches (iOS relaunching
/// the app for a Bluetooth event after it was closed to save memory), so syncing resumes on its own.
final class PhoneAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        PhoneBLEPeripheral.shared.start()
        BackgroundRefresh.schedule()
        return true
    }
}

@main
struct BatteryHubApp: App {
    @UIApplicationDelegateAdaptor(PhoneAppDelegate.self) private var appDelegate
    @StateObject private var model = HubModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            DashboardView()
                .environmentObject(model)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                model.isForeground = true
                model.startForegroundMonitoring()
                Task { await model.refresh(force: true) }
            case .background:
                model.isForeground = false
                model.stopForegroundMonitoring()
                BackgroundRefresh.schedule()
            default:
                break
            }
        }
        // Opportunistic background refresh: iOS decides when (often every few hours).
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await MainActor.run {
                PhoneBLEPeripheral.shared.start()
                PhoneBLEPeripheral.shared.notifyChange()
            }
            let snapshot = await LocalCollector.snapshot()
            await SyncCoordinator.shared.sync(local: snapshot)
            await BackgroundRefresh.schedule()
        }
    }
}

enum BackgroundRefresh {
    /// Must match BGTaskSchedulerPermittedIdentifiers in Info.plist.
    static let identifier = "com.batteryhub.refresh"

    @MainActor
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
