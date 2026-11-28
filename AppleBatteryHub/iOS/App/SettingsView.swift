import SwiftUI
import UniformTypeIdentifiers
import BatteryHubKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var deviceName = LocalIdentity.customName ?? ""
    @State private var mode = SyncMode.current
    @State private var showFolderPicker = false
    @State private var folderPath = SharedFolder.displayPath
    @State private var folderError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone", text: $deviceName)
                        .textInputAutocapitalization(.words)
                } header: {
                    Text("This Device's Name")
                } footer: {
                    Text("iOS doesn't share your device's name with apps, so type how it should appear on your Mac.")
                }

                Section("Connection") {
                    Text("Battery Hub talks to your Mac directly over Bluetooth – no iCloud. Keep Battery Hub running on the Mac and don't swipe this app away in the app switcher.")
                        .font(.footnote)
                }

                Section("Shortcuts Automations") {
                    AutomationStep(number: 1, text: "Open Shortcuts › Automation › New Automation.")
                    AutomationStep(number: 2, text: "Choose Battery Level (for example \"Falls Below 50%\") or Charger (Is Connected / Is Disconnected).")
                    AutomationStep(number: 3, text: "Select Run Immediately.")
                    AutomationStep(number: 4, text: "Add the Battery Hub action \"Update iPhone Battery\".")
                    Text("Create a few Battery Level automations (e.g. 80%, 50%, 20%) plus both Charger automations so your Mac sees regular updates.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("About the Data") {
                    Text("iOS doesn't allow continuous background battery monitoring, and there is no public API for AirPods or Apple Watch battery on iPhone. AirPods levels come from your Mac while they're connected to it. Every reading shows its age.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save(); dismiss() }
                }
            }
            .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
                switch result {
                case .success(let url):
                    do {
                        try SharedFolder.saveBookmark(for: url)
                        folderPath = SharedFolder.displayPath
                        folderError = nil
                    } catch {
                        folderError = error.localizedDescription
                    }
                case .failure(let error):
                    folderError = error.localizedDescription
                }
            }
        }
    }

    private func save() {
        LocalIdentity.customName = deviceName
    }
}

private struct AutomationStep: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.accentColor.opacity(0.18)))
            Text(text).font(.subheadline)
        }
    }
}
