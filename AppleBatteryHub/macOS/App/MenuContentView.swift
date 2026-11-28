import SwiftUI
import AppKit
import BatteryHubKit

struct MenuContentView: View {
    @EnvironmentObject private var model: MacHubModel
    private let showsMenuBarHint: Bool
    @State private var showSettings = false
    @State private var nameDraft = LocalIdentity.customName ?? ""

    init(showsMenuBarHint: Bool = false) {
        self.showsMenuBarHint = showsMenuBarHint
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 12) {
                header

                if model.devices.isEmpty {
                    EmptyBatteriesView()
                        .frame(maxWidth: .infinity, minHeight: 110)
                } else {
                    BatteriesMediumView(devices: model.devices, now: context.date)
                        .frame(height: 112)
                        .padding(.horizontal, 6)
                        .background(WidgetBackground().clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)))

                    VStack(spacing: 0) {
                        ForEach(Array(model.devices.enumerated()), id: \.element.id) { index, device in
                            if index > 0 { Divider().padding(.leading, 46) }
                            DeviceRow(device: device, now: context.date)
                                .padding(.vertical, 6)
                                .padding(.horizontal, 10)
                        }
                    }
                    .background(WidgetBackground().clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)))
                }

                footer(now: context.date)

                if showsMenuBarHint {
                    Label("Battery Hub keeps running in your menu bar. Click its battery icon at the top of the screen any time.",
                          systemImage: "menubar.arrow.up.rectangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if showSettings { settings }

                Divider()
                HStack {
                    Button(showSettings ? "Hide Settings" : "Settings…") {
                        withAnimation(.snappy) { showSettings.toggle() }
                    }
                    Spacer()
                    Button("Quit Battery Hub") { NSApp.terminate(nil) }
                }
                .buttonStyle(.borderless)
                .font(.callout)
            }
            .padding(14)
            .frame(width: 340)
        }
        .onAppear { model.refreshNow() }
    }

    private var header: some View {
        HStack {
            Text("Batteries").font(.headline)
            Spacer()
            if model.isSyncing {
                ProgressView().controlSize(.small)
            } else {
                Button { Task { await model.sync(force: true) } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh all devices")
            }
        }
    }

    private func footer(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(model.bluetoothStatusText,
                  systemImage: model.bluetoothStatus == .live ? "dot.radiowaves.left.and.right" : "icloud")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(model.bluetoothStatus == .live ? Color.green : Color.secondary)
            if let error = model.syncError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Mac name", text: $nameDraft, prompt: Text(LocalCollector.defaultName))
                    .textFieldStyle(.roundedBorder)
                Button("Save") {
                    LocalIdentity.customName = nameDraft
                    Task { await model.sync(force: true) }
                }
                .controlSize(.small)
            }

            Toggle("Open at Login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))

            Text("MacBook updates instantly when its battery changes. iPhone readings arrive when the iPhone app, a Shortcut automation or a background refresh runs. AirPods levels are read on this Mac. Everything reaches your iPhone directly over Bluetooth.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
