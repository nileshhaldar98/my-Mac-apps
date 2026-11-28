import SwiftUI
import BatteryHubKit

struct DashboardView: View {
    @EnvironmentObject private var model: HubModel
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                List {
                    if needsSetup {
                        Section {
                            SetupBanner { showSettings = true }
                        }
                    }

                    if !model.devices.isEmpty {
                        Section {
                            BatteriesMediumView(devices: model.devices, now: context.date)
                                .frame(height: 118)
                                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                        }
                    }

                    Section {
                        if model.devices.isEmpty {
                            ContentUnavailableView("No Devices Yet",
                                                   systemImage: "battery.0percent",
                                                   description: Text("Pull to refresh. Open Battery Hub on your Mac to add it here."))
                        } else {
                            ForEach(model.devices) { device in
                                DeviceRow(device: device, now: context.date)
                                    .padding(.vertical, 4)
                            }
                        }
                    } header: {
                        Text("Devices")
                    } footer: {
                        SyncStatusFooter(lastSync: model.lastSync, error: model.syncError, now: context.date)
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("Batteries")
            .refreshable { await model.refresh(force: true) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if model.isSyncing { ProgressView() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings, onDismiss: {
                Task { await model.refresh(force: true) }
            }) {
                SettingsView()
            }
        }
    }

    private var needsSetup: Bool {
        false
    }
}

private struct SetupBanner: View {
    var action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Connect to your Mac", systemImage: "laptopcomputer.and.iphone")
                .font(.headline)
            Text("Open Battery Hub on your Mac once, then choose iCloud Drive › Battery Hub here so both devices share the same dashboard.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Set Up Sync", action: action)
                .buttonStyle(.borderedProminent)
                .padding(.top, 2)
        }
        .padding(.vertical, 6)
    }
}

private struct SyncStatusFooter: View {
    let lastSync: Date?
    let error: String?
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            if let contact = PhoneBLEPeripheral.shared.lastMacContact, now.timeIntervalSince(contact) < 120 {
                Label("Connected to your Mac via Bluetooth", systemImage: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.green)
            } else {
                Label("Looking for your Mac over Bluetooth… Keep it nearby with Battery Hub running.", systemImage: "antenna.radiowaves.left.and.right")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
    }
}

#Preview {
    DashboardView().environmentObject(HubModel())
}
