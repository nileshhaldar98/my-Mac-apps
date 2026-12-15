import EditMouseCore
import SwiftUI

struct LiveTestView: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var log: LiveLog

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    var body: some View {
        Form {
            Section {
                LabeledContent("Mouse capture") {
                    Label(state.tapRunning ? "Running" : "Off: needs Accessibility permission",
                          systemImage: state.tapRunning ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(state.tapRunning ? .green : .orange)
                }
                LabeledContent("App in front") {
                    Text(state.frontmostName)
                }
                LabeledContent("Active profile") {
                    Text(state.activeProfileName)
                }
            } footer: {
                Text("Press mouse buttons, scroll, or hold a button and drag. You'll see what EditMouse receives and what it fires. Buttons: 3 middle, 4 back, 5 forward, 6+ extra. Left and right clicks are never touched. While this window is in front, only the Global profile is active.")
            }

            Section {
                if log.lines.isEmpty {
                    Text("Nothing yet. Press an extra mouse button.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(log.lines) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(Self.timeFormat.string(from: line.time))
                                .foregroundStyle(.tertiary)
                            Text(line.text)
                                .foregroundStyle(line.text.hasPrefix("→") ? Color.accentColor : .primary)
                        }
                        .font(.system(.callout, design: .monospaced))
                    }
                }
            } header: {
                HStack {
                    Text("Events")
                    Spacer()
                    Button("Clear") { log.clear() }
                        .controlSize(.small)
                        .disabled(log.lines.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Live Test")
        .onAppear { log.isVisible = true }
        .onDisappear { log.isVisible = false }
    }
}
