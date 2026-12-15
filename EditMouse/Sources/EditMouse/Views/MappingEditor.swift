import AppKit
import EditMouseCore
import SwiftUI

private enum TriggerType: String, CaseIterable {
    case button = "Mouse button", scroll = "Scroll", gesture = "Gesture (hold + drag)"
}

private enum ActionType: String, CaseIterable {
    case editorCommand = "Editing command"
    case shortcut = "Keyboard shortcut"
    case sequence = "Shortcut sequence (macro)"
    case builtin = "Built-in action"
    case text = "Type text"
    case open = "Open app / file / URL"
    case shell = "Shell script"
    case appleScript = "AppleScript"
    case passThrough = "Pass through (do nothing)"
}

struct MappingEditor: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    private let original: Mapping
    private let onSave: (Mapping) -> Void

    @State private var name: String
    @State private var enabled: Bool
    @State private var modifiers: Modifiers

    @State private var triggerType: TriggerType
    @State private var button: Int
    @State private var click: ClickType
    @State private var direction: Direction
    @State private var holdingButton: Int // 0 = none
    @State private var detecting = false

    @State private var actionType: ActionType
    @State private var shortcut: Shortcut?
    @State private var steps: [SequenceStep]
    @State private var builtin: BuiltinAction
    @State private var text: String
    @State private var openTarget: String
    @State private var shell: String
    @State private var appleScript: String

    @State private var editorApp: EditorApp
    @State private var commandID: String?
    @State private var commandSearch = ""

    init(mapping: Mapping, profileBundleID: String? = nil, isNew: Bool = false, onSave: @escaping (Mapping) -> Void) {
        original = mapping
        self.onSave = onSave
        // Global profile: offer Premiere's commands first.
        let app = EditorCommands.app(forBundleID: profileBundleID) ?? EditorCommands.premiere
        _editorApp = State(initialValue: app)
        _name = State(initialValue: mapping.name)
        _enabled = State(initialValue: mapping.enabled)
        _modifiers = State(initialValue: mapping.trigger.modifiers)

        var tType = TriggerType.button, tButton = 4, tClick = ClickType.single
        var tDirection = Direction.up, tHolding = 0
        switch mapping.trigger.kind {
        case let .button(number, c): tType = .button; tButton = number; tClick = c
        case let .scroll(d, holding): tType = .scroll; tDirection = d; tHolding = holding ?? 0
        case let .gesture(b, d): tType = .gesture; tButton = b; tDirection = d
        }
        _triggerType = State(initialValue: tType)
        _button = State(initialValue: tButton)
        _click = State(initialValue: tClick)
        _direction = State(initialValue: tDirection)
        _holdingButton = State(initialValue: tHolding)

        var aType = ActionType.shortcut
        var aShortcut: Shortcut?, aSteps: [SequenceStep] = [], aBuiltin = BuiltinAction.undo
        var aText = "", aOpen = "", aShell = "", aScript = ""
        switch mapping.action {
        case let .shortcut(s):
            aShortcut = s
            if let command = EditorCommands.command(in: app, shortcut: s, name: mapping.name) {
                aType = .editorCommand
                _commandID = State(initialValue: command.id)
            } else {
                aType = .shortcut
            }
        case let .sequence(s): aType = .sequence; aSteps = s
        case let .builtin(b): aType = .builtin; aBuiltin = b
        case let .text(t): aType = .text; aText = t
        case let .open(o): aType = .open; aOpen = o
        case let .shell(s): aType = .shell; aShell = s
        case let .appleScript(s): aType = .appleScript; aScript = s
        case .passThrough: aType = .passThrough
        }
        // New mappings start on the editing-command list: that's what most people want.
        if isNew { aType = .editorCommand; aShortcut = nil }
        _actionType = State(initialValue: aType)
        _shortcut = State(initialValue: aShortcut)
        _steps = State(initialValue: aSteps)
        _builtin = State(initialValue: aBuiltin)
        _text = State(initialValue: aText)
        _openTarget = State(initialValue: aOpen)
        _shell = State(initialValue: aShell)
        _appleScript = State(initialValue: aScript)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name (optional)", text: $name)
                    Toggle("Enabled", isOn: $enabled)
                }
                triggerSection
                actionSection
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Text(buildTrigger().description).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { stopDetecting(); dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    stopDetecting()
                    onSave(Mapping(id: original.id, name: name, enabled: enabled,
                                   trigger: buildTrigger(), action: buildAction()))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
            .padding(12)
        }
        .frame(width: 560, height: 620)
        .onDisappear { stopDetecting() }
    }

    // MARK: Trigger

    private var triggerSection: some View {
        Section("When I…") {
            Picker("Trigger", selection: $triggerType) {
                ForEach(TriggerType.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }

            switch triggerType {
            case .button:
                buttonPicker("Button", selection: $button)
                Picker("Press", selection: $click) {
                    ForEach(ClickType.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            case .scroll:
                Picker("Direction", selection: $direction) {
                    ForEach(Direction.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Picker("While holding", selection: $holdingButton) {
                    Text("No mouse button").tag(0)
                    ForEach(3 ... 16, id: \.self) { Text(Self.buttonName($0)).tag($0) }
                }
            case .gesture:
                buttonPicker("Hold", selection: $button)
                Picker("Drag", selection: $direction) {
                    ForEach(Direction.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }

            LabeledContent("With keys held") {
                HStack(spacing: 6) {
                    ForEach(Modifiers.ordered, id: \.1) { flag, symbol in
                        Toggle(symbol, isOn: Binding(
                            get: { modifiers.contains(flag) },
                            set: { if $0 { modifiers.insert(flag) } else { modifiers.remove(flag) } }
                        ))
                        .toggleStyle(.button)
                    }
                }
            }
        }
    }

    private func buttonPicker(_ title: String, selection: Binding<Int>) -> some View {
        LabeledContent(title) {
            HStack {
                Picker("", selection: selection) {
                    ForEach(3 ... 16, id: \.self) { Text(Self.buttonName($0)).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Button(detecting ? "Press a mouse button…" : "Detect") {
                    if detecting { stopDetecting(); return }
                    detecting = true
                    state.capture.captureButton = { number in
                        selection.wrappedValue = number
                        detecting = false
                    }
                }
                .disabled(!state.tapRunning)
                .help(state.tapRunning ? "Click, then press the mouse button you want" : "Needs Accessibility permission")
            }
        }
    }

    static func buttonName(_ number: Int) -> String {
        switch number {
        case 3: return "Button 3 (middle)"
        case 4: return "Button 4 (back)"
        case 5: return "Button 5 (forward)"
        default: return "Button \(number)"
        }
    }

    private func stopDetecting() {
        if detecting { state.capture.captureButton = nil }
        detecting = false
    }

    private func buildTrigger() -> Trigger {
        switch triggerType {
        case .button: return Trigger(.button(number: button, click: click), modifiers: modifiers)
        case .scroll: return Trigger(.scroll(direction: direction, holdingButton: holdingButton == 0 ? nil : holdingButton), modifiers: modifiers)
        case .gesture: return Trigger(.gesture(button: button, direction: direction), modifiers: modifiers)
        }
    }

    // MARK: Action

    private var actionSection: some View {
        Section("…do this") {
            Picker("Action", selection: $actionType) {
                ForEach(ActionType.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }

            switch actionType {
            case .editorCommand:
                editorCommandRows
            case .shortcut:
                LabeledContent("Shortcut") { ShortcutField(shortcut: $shortcut) }
            case .sequence:
                ForEach($steps) { $step in
                    HStack {
                        ShortcutField(shortcut: Binding(get: { step.shortcut }, set: { if let s = $0 { step.shortcut = s } }))
                        Stepper("then wait \(step.delayMs) ms", value: $step.delayMs, in: 0 ... 5000, step: 25)
                        Button(role: .destructive) { steps.removeAll { $0.id == step.id } } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Button("Add Step") { steps.append(SequenceStep(shortcut: Shortcut(Key.z, .command))) }
            case .builtin:
                Picker("Built-in", selection: $builtin) {
                    ForEach(BuiltinAction.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            case .text:
                TextEditor(text: $text).frame(minHeight: 80).font(.body)
            case .open:
                HStack {
                    TextField("/Applications/App.app, ~/file.mov or https://…", text: $openTarget)
                    Button("Choose…") { chooseFile() }
                }
            case .shell:
                TextEditor(text: $shell).frame(minHeight: 100).font(.system(.body, design: .monospaced))
                Text("Runs with zsh in the background.").font(.caption).foregroundStyle(.secondary)
            case .appleScript:
                TextEditor(text: $appleScript).frame(minHeight: 100).font(.system(.body, design: .monospaced))
            case .passThrough:
                Text("The original click or scroll reaches the app unchanged. Use it in an app profile to switch off a Global mapping there.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var editorCommandRows: some View {
        Picker("App", selection: Binding(get: { editorApp.id }, set: { id in
            if let app = EditorCommands.apps.first(where: { $0.id == id }) {
                editorApp = app
                commandID = nil
            }
        })) {
            ForEach(EditorCommands.apps) { Text($0.name).tag($0.id) }
        }
        TextField("Filter commands", text: $commandSearch, prompt: Text("Search \(editorApp.commands.count) commands, e.g. ripple"))
        Picker("Command", selection: Binding(get: { commandID }, set: { id in
            commandID = id
            guard let command = editorApp.commands.first(where: { $0.id == id }) else { return }
            shortcut = command.shortcut
            // Name the mapping after the command unless the user typed their own name.
            let previous = editorApp.commands.map(\.name)
            if name.isEmpty || previous.contains(name) { name = command.name }
        })) {
            Text("Choose…").tag(String?.none)
            ForEach(editorApp.categories, id: \.self) { category in
                let commands = filteredCommands.filter { $0.category == category }
                if !commands.isEmpty {
                    Section(category) {
                        ForEach(commands) { command in
                            Text("\(command.name)   \(command.shortcut.description)").tag(Optional(command.id))
                        }
                    }
                }
            }
        }
        if let shortcut {
            LabeledContent("Sends", value: shortcut.description)
        }
        Text("These are \(editorApp.name)'s default Mac shortcuts. If you changed one in the app, pick Keyboard shortcut and record yours instead.")
            .font(.caption).foregroundStyle(.secondary)
    }

    private var filteredCommands: [EditorCommand] {
        let query = commandSearch.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return editorApp.commands }
        return editorApp.commands.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.category.localizedCaseInsensitiveContains(query)
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.treatsFilePackagesAsDirectories = false
        if panel.runModal() == .OK, let url = panel.url { openTarget = url.path }
    }

    private func buildAction() -> Action {
        switch actionType {
        case .shortcut, .editorCommand: return shortcut.map(Action.shortcut) ?? .passThrough
        case .sequence: return .sequence(steps)
        case .builtin: return .builtin(builtin)
        case .text: return .text(text)
        case .open: return .open(openTarget)
        case .shell: return .shell(shell)
        case .appleScript: return .appleScript(appleScript)
        case .passThrough: return .passThrough
        }
    }

    private var isValid: Bool {
        switch actionType {
        case .shortcut: return shortcut != nil
        case .editorCommand: return shortcut != nil && commandID != nil
        case .sequence: return !steps.isEmpty
        case .text: return !text.isEmpty
        case .open: return !openTarget.trimmingCharacters(in: .whitespaces).isEmpty
        case .shell: return !shell.trimmingCharacters(in: .whitespaces).isEmpty
        case .appleScript: return !appleScript.trimmingCharacters(in: .whitespaces).isEmpty
        case .builtin, .passThrough: return true
        }
    }
}

// MARK: - Shortcut recorder

final class KeyRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    private var monitor: Any?

    func start(onRecord: @escaping (Shortcut) -> Void) {
        stop()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            var modifiers: Modifiers = []
            let flags = event.modifierFlags
            if flags.contains(.command) { modifiers.insert(.command) }
            if flags.contains(.shift) { modifiers.insert(.shift) }
            if flags.contains(.option) { modifiers.insert(.option) }
            if flags.contains(.control) { modifiers.insert(.control) }
            // macOS sets the fn flag on arrows and F-keys by itself, so it is left out here.
            onRecord(Shortcut(event.keyCode, modifiers))
            self?.stop()
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
    }
}

struct ShortcutField: View {
    @Binding var shortcut: Shortcut?
    @StateObject private var recorder = KeyRecorder()

    var body: some View {
        Button {
            if recorder.isRecording {
                recorder.stop()
            } else {
                recorder.start { shortcut = $0 }
            }
        } label: {
            Text(recorder.isRecording ? "Press the shortcut…" : (shortcut?.description ?? "Click to record"))
                .font(.system(.body, design: .monospaced))
                .frame(minWidth: 150)
        }
        .onDisappear { recorder.stop() }
    }
}
