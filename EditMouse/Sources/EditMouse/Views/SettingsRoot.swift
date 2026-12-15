import AppKit
import EditMouseCore
import SwiftUI
import UniformTypeIdentifiers

enum SidebarItem: Hashable {
    case general, liveTest, profile(UUID)
}

struct SettingsRoot: View {
    @EnvironmentObject var state: AppState
    @State private var selection: SidebarItem? = .liveTest

    var body: some View {
        VStack(spacing: 0) {
            if !state.trusted { PermissionBanner() }
            NavigationSplitView {
                List(selection: $selection) {
                    Section("EditMouse") {
                        Label("General", systemImage: "gearshape").tag(SidebarItem.general)
                        Label("Live Test", systemImage: "waveform.path.ecg").tag(SidebarItem.liveTest)
                    }
                    Section("Profiles") {
                        ForEach(state.config.profiles) { profile in
                            Label(profile.name, systemImage: profile.isGlobal ? "globe" : "app.dashed")
                                .foregroundStyle(profile.enabled ? .primary : .secondary)
                                .tag(SidebarItem.profile(profile.id))
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    AddProfileMenu(selection: $selection)
                        .padding(10)
                }
                .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            } detail: {
                detail
            }
        }
        .alert("EditMouse", isPresented: Binding(
            get: { state.errorMessage != nil },
            set: { if !$0 { state.errorMessage = nil } }
        )) {
            Button("OK") { state.errorMessage = nil }
        } message: {
            Text(state.errorMessage ?? "")
        }
    }

    @ViewBuilder private var detail: some View {
        switch selection {
        case .general:
            GeneralView()
        case .liveTest:
            LiveTestView(log: state.liveLog)
        case let .profile(id):
            if let index = state.config.profiles.firstIndex(where: { $0.id == id }) {
                ProfileView(profile: $state.config.profiles[index], selection: $selection)
                    .id(id)
            } else {
                placeholder
            }
        case nil:
            placeholder
        }
    }

    private var placeholder: some View {
        Text("Pick a profile on the left").foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PermissionBanner: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.raised.fill").font(.title2).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("EditMouse needs Accessibility permission").font(.headline)
                Text("It reads your mouse buttons and scroll wheel and sends keyboard shortcuts to your editing apps. macOS only allows that for apps you approve. Turn EditMouse on in System Settings › Privacy & Security › Accessibility; it starts working within a couple of seconds, no restart needed.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            VStack(alignment: .trailing) {
                Button("Ask for Permission") { state.requestPermission() }
                Button("Open Settings") { state.openAccessibilitySettings() }
            }
        }
        .padding(14)
        .background(Color.orange.opacity(0.12))
    }
}

struct AddProfileMenu: View {
    @EnvironmentObject var state: AppState
    @Binding var selection: SidebarItem?

    var body: some View {
        Menu {
            Section("Running apps") {
                ForEach(runningApps, id: \.bundleIdentifier) { app in
                    Button(app.localizedName ?? app.bundleIdentifier ?? "App") {
                        add(name: app.localizedName ?? "App", bundleID: app.bundleIdentifier ?? "")
                    }
                }
            }
            Button("Choose App…") { chooseApp() }
            Divider()
            Menu("Editor presets") {
                ForEach(Presets.allAppPresets()) { preset in
                    Button(preset.name) { selection = .profile(state.addPreset(preset)) }
                }
            }
        } label: {
            Label("Add App Profile", systemImage: "plus")
                .frame(maxWidth: .infinity)
        }
        .menuStyle(.borderedButton)
    }

    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private func add(name: String, bundleID: String) {
        guard !bundleID.isEmpty else { return }
        selection = .profile(state.addProfile(name: name, bundleID: bundleID))
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
              let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? url.deletingPathExtension().lastPathComponent
        add(name: name, bundleID: id)
    }
}
