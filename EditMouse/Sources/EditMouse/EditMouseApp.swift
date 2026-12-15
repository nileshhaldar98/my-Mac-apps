import AppKit
import EditMouseCore
import SwiftUI

@main
struct EditMouseApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        MenuBarExtra {
            MenuContent().environmentObject(state)
        } label: {
            Image(systemName: state.config.enabled ? "computermouse.fill" : "computermouse")
        }

        Window("EditMouse Settings", id: "settings") {
            SettingsRoot()
                .environmentObject(state)
                .frame(minWidth: 880, minHeight: 560)
        }
        .windowResizability(.contentMinSize)
    }
}

struct MenuContent: View {
    @EnvironmentObject var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Toggle("Enabled", isOn: $state.config.enabled)
        Text("Active profile: \(state.activeProfileName)")
        if !state.trusted {
            Text("⚠︎ Needs Accessibility permission")
        }
        Divider()
        Button("Settings…") {
            openWindow(id: "settings")
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut(",")
        Divider()
        Button("Quit EditMouse") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
