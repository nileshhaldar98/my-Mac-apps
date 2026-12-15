import AppKit
import EditMouseCore
import SwiftUI
import UniformTypeIdentifiers

enum SidebarItem: Hashable {
    case permission, general, liveTest, profile(UUID)
}

/// System Settings–style sidebar icon: a white symbol on a small coloured rounded square.
struct SettingsIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

struct SettingsRoot: View {
    @EnvironmentObject var state: AppState
    @State private var selection: SidebarItem?

    init(initialSelection: SidebarItem? = nil) {
        _selection = State(initialValue: initialSelection)
    }

    // Keep NavigationSplitView as the window's root and don't stack banners above the
    // detail column: both made macOS draw an empty window.
    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                if !state.trusted {
                    Section {
                        Label { Text("Allow Access").fontWeight(.semibold) } icon: {
                            SettingsIcon(symbol: "hand.raised.fill", color: .orange)
                        }
                        .tag(SidebarItem.permission)
                    }
                }
                Section {
                    Label { Text("General") } icon: { SettingsIcon(symbol: "gearshape.fill", color: .gray) }
                        .tag(SidebarItem.general)
                    Label { Text("Live Test") } icon: { SettingsIcon(symbol: "waveform.path.ecg", color: .green) }
                        .tag(SidebarItem.liveTest)
                }
                Section("Profiles") {
                    ForEach(state.config.profiles) { profile in
                        Label {
                            Text(profile.name)
                                .foregroundStyle(profile.enabled ? .primary : .secondary)
                        } icon: {
                            ProfileIcon(profile: profile)
                        }
                        .tag(SidebarItem.profile(profile.id))
                    }
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom) {
                AddProfileMenu(selection: $selection)
                    .padding(10)
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 300)
        } detail: {
            detail
        }
        .navigationTitle("EditMouse")
        .onAppear {
            if selection == nil { selection = state.trusted ? .liveTest : .permission }
            NSApp.activate(ignoringOtherApps: true)
        }
        .onChange(of: state.trusted) { _, trusted in
            if trusted, selection == .permission { selection = .liveTest }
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
        case .permission:
            PermissionView()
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
        ContentUnavailableView("Pick a profile", systemImage: "computermouse",
                               description: Text("Choose a profile in the sidebar to see its mappings."))
    }
}

/// The app's own icon when it's installed, otherwise a coloured symbol.
struct ProfileIcon: View {
    let profile: Profile

    var body: some View {
        if profile.isGlobal {
            SettingsIcon(symbol: "globe", color: .blue)
        } else if let image = Self.appIcon(bundleID: profile.bundleID) {
            Image(nsImage: image).resizable().frame(width: 22, height: 22)
        } else {
            SettingsIcon(symbol: "app.fill", color: .purple)
        }
    }

    private static var cache: [String: NSImage] = [:]

    static func appIcon(bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let cached = cache[bundleID] { return cached }
        // Presets store a prefix ("com.adobe.PremierePro"); look for any installed version.
        let workspace = NSWorkspace.shared
        var url = workspace.urlForApplication(withBundleIdentifier: bundleID)
        if url == nil {
            let running = workspace.runningApplications.first { $0.bundleIdentifier?.hasPrefix(bundleID) == true }
            url = running?.bundleURL
        }
        if url == nil, let apps = try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: "/Applications"), includingPropertiesForKeys: nil) {
            for folder in apps {
                let candidates = folder.pathExtension == "app" ? [folder]
                    : ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                        .filter { $0.pathExtension == "app" }
                if let match = candidates.first(where: { Bundle(url: $0)?.bundleIdentifier?.hasPrefix(bundleID) == true }) {
                    url = match
                    break
                }
            }
        }
        guard let url else { return nil }
        let icon = workspace.icon(forFile: url.path)
        cache[bundleID] = icon
        return icon
    }
}

struct PermissionView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.orange)
                        .frame(width: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Allow EditMouse to use your mouse")
                            .font(.title3.weight(.semibold))
                        Text("EditMouse reads your extra mouse buttons and scroll wheel and sends shortcuts to your editing apps. macOS only lets apps you approve do that.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 6)
            }
            Section("How to allow it") {
                step(1, "Click Open Accessibility Settings below.")
                step(2, "Find EditMouse in the list and switch it on.")
                step(3, "Come back here. EditMouse starts in a couple of seconds, with no restart needed.")
            }
            Section {
                HStack {
                    Spacer()
                    Button("Open Accessibility Settings") {
                        state.requestPermission()
                        state.openAccessibilitySettings()
                    }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                }
            } footer: {
                Text("Updated EditMouse but it stopped working? Remove it from the Accessibility list with the – button and switch it on again: macOS ties the permission to each version.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Allow Access")
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)")
                .font(.callout.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: Circle())
            Text(text)
            Spacer(minLength: 0)
        }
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
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .controlSize(.large)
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
