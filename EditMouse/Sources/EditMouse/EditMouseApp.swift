import AppKit
import ApplicationServices
import EditMouseCore
import SwiftUI

/// Owns the app state and the Settings window. The window is a plain AppKit window
/// hosting SwiftUI: SwiftUI's own Window scene drew an empty window in this
/// menu-bar-only app.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        DebugSnapshot.runIfRequested(state: state)
        DebugDump.run()
        if ProcessInfo.processInfo.environment["EDITMOUSE_DUMP"] != nil { showSettings() }
        #endif
        // Menu-bar app: open Settings at launch only while permission is still missing.
        if !AXIsProcessTrusted() { showSettings() }
    }

    // Opening the app again from Finder, Launchpad or Spotlight shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return true
    }

    func showSettings() {
        if settingsWindow == nil {
            var initial: SidebarItem?
            #if DEBUG
            switch ProcessInfo.processInfo.environment["EDITMOUSE_SELECT"] {
            case "general": initial = .general
            case "profile": initial = state.config.profiles.dropFirst().first.map { .profile($0.id) }
            default: break
            }
            #endif
            let root = SettingsRoot(initialSelection: initial)
                .environmentObject(state)
                .frame(minWidth: 880, minHeight: 560)
            let host = NSHostingController(rootView: root)
            host.sceneBridgingOptions = [.title, .toolbars]
            let window = NSWindow(contentViewController: host)
            window.title = "EditMouse"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 960, height: 620))
            window.center()
            window.setFrameAutosaveName("EditMouseSettings")
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

@main
struct EditMouseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(openSettings: { appDelegate.showSettings() })
                .environmentObject(appDelegate.state)
        } label: {
            MenuBarIcon(state: appDelegate.state)
        }
    }
}

private struct MenuBarIcon: View {
    @ObservedObject var state: AppState
    var body: some View {
        Image(systemName: state.config.enabled ? "computermouse.fill" : "computermouse")
    }
}

struct MenuContent: View {
    @EnvironmentObject var state: AppState
    let openSettings: () -> Void

    var body: some View {
        if !state.trusted {
            Button("⚠︎ Allow Accessibility Access…") {
                state.requestPermission()
                state.openAccessibilitySettings()
            }
            Divider()
        }

        Toggle("EditMouse On", isOn: $state.config.enabled)
            .keyboardShortcut("e")
        Text("Active: \(state.activeProfileName)  ·  \(state.frontmostName)")

        Divider()

        Menu("Profiles") {
            ForEach($state.config.profiles) { $profile in
                Toggle(profile.name, isOn: $profile.enabled)
            }
        }

        Divider()

        Button("Settings…", action: openSettings)
            .keyboardShortcut(",")

        Divider()

        Button("Quit EditMouse") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
