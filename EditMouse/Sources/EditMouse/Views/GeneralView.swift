import AppKit
import EditMouseCore
import SwiftUI
import UniformTypeIdentifiers

struct GeneralView: View {
    @EnvironmentObject var state: AppState
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                Toggle("Enable EditMouse", isOn: $state.config.enabled)
                Toggle("Launch at login", isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { state.setLaunchAtLogin($0) }
                ))
            }

            Section("Timing") {
                Stepper("Long press: \(state.config.longPressMs) ms",
                        value: $state.config.longPressMs, in: 200 ... 1500, step: 50)
                Stepper("Double-click window: \(state.config.doubleClickMs) ms",
                        value: $state.config.doubleClickMs, in: 150 ... 600, step: 25)
                LabeledContent("Gesture distance: \(Int(state.config.gestureThreshold)) px") {
                    Slider(value: $state.config.gestureThreshold, in: 20 ... 200, step: 5).frame(width: 220)
                }
                LabeledContent(String(format: "Scroll per action: %.1f lines", state.config.scrollStep)) {
                    Slider(value: $state.config.scrollStep, in: 0.2 ... 5, step: 0.1).frame(width: 220)
                }
                Stepper("Key press length: \(state.config.keyDelayMs) ms",
                        value: $state.config.keyDelayMs, in: 0 ... 50, step: 2)
                Text("Raise key press length if an app sometimes misses shortcuts EditMouse sends.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Backup") {
                HStack {
                    Button("Export Settings…") { export() }
                    Button("Import Settings…") { importSettings() }
                    Spacer()
                    Button("Reset to Starter Presets…", role: .destructive) { confirmReset = true }
                }
                LabeledContent("Settings file") {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([AppState.configURL])
                    }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Replace all profiles and mappings with the starter presets?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { state.resetToPresets() }
        } message: {
            Text("Export your settings first if you want to keep them.")
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "EditMouse Settings.json"
        if panel.runModal() == .OK, let url = panel.url { state.exportConfig(to: url) }
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url { state.importConfig(from: url) }
    }
}
