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
        VStack(alignment: .leading, spacing: 12) {
            Text("Live Test").font(.title2.weight(.semibold))
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("Input capture").foregroundStyle(.secondary)
                    Label(state.tapRunning ? "Running" : "Stopped (needs Accessibility permission)",
                          systemImage: state.tapRunning ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .foregroundStyle(state.tapRunning ? .green : .red)
                }
                GridRow {
                    Text("App in front").foregroundStyle(.secondary)
                    Text("\(state.frontmostName)  \(state.frontmostBundleID ?? "")")
                        .textSelection(.enabled)
                }
                GridRow {
                    Text("Active profile").foregroundStyle(.secondary)
                    Text(state.activeProfileName)
                }
            }
            Text("Press mouse buttons, scroll, or hold a button and drag: this shows what EditMouse sees and what it fires. Buttons: 3 middle, 4 back, 5 forward, 6+ extra. Left and right clicks are never touched. Note: while this window is in front, only the Global profile is active.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("Events").font(.headline)
                Spacer()
                Button("Clear") { log.clear() }
            }
            List(log.lines) { line in
                HStack(alignment: .firstTextBaseline) {
                    Text(Self.timeFormat.string(from: line.time)).foregroundStyle(.secondary)
                    Text(line.text).foregroundStyle(line.text.hasPrefix("→") ? Color.accentColor : .primary)
                }
                .font(.system(.callout, design: .monospaced))
            }
            .listStyle(.bordered)
        }
        .padding(16)
        .onAppear { log.isVisible = true }
        .onDisappear { log.isVisible = false }
    }
}
