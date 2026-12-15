import EditMouseCore
import SwiftUI

struct ProfileView: View {
    @EnvironmentObject var state: AppState
    @Binding var profile: Profile
    @Binding var selection: SidebarItem?

    @State private var search = ""
    @State private var editing: Mapping?
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(16)
            Divider()
            if profile.mappings.isEmpty {
                VStack(spacing: 8) {
                    Text("No mappings yet").font(.headline)
                    Text("Add one to turn a mouse button, scroll or gesture into a shortcut.")
                        .foregroundStyle(.secondary)
                    Button("Add Mapping") { newMapping() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Search mappings")
        #if DEBUG
        .onAppear {
            if ProcessInfo.processInfo.environment["EDITMOUSE_NEWMAPPING"] != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { newMapping() }
            }
        }
        #endif
        .toolbar {
            ToolbarItem {
                Button { newMapping() } label: { Label("Add Mapping", systemImage: "plus") }
            }
        }
        .sheet(item: $editing) { mapping in
            MappingEditor(mapping: mapping, profileBundleID: profile.bundleID,
                          isNew: !profile.mappings.contains { $0.id == mapping.id }) { saved in upsert(saved) }
                .environmentObject(state)
        }
        .confirmationDialog("Delete the “\(profile.name)” profile and its \(profile.mappings.count) mappings?",
                            isPresented: $confirmDelete) {
            Button("Delete Profile", role: .destructive) {
                let id = profile.id
                selection = .liveTest
                DispatchQueue.main.async { state.deleteProfile(id) }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            ProfileIcon(profile: profile)
                .scaleEffect(2.0)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 4) {
                TextField("Profile name", text: $profile.name)
                    .textFieldStyle(.plain)
                    .font(.title2.weight(.semibold))
                Text(profile.isGlobal
                     ? "Works in every app. App profiles override it; anything they don't map falls back to here."
                     : "Active while \(profile.name) is in front (\(profile.bundleID ?? "")).")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("Enabled", isOn: $profile.enabled).toggleStyle(.switch)
            if !profile.isGlobal {
                Menu {
                    Button("Duplicate Profile") {
                        if let id = state.duplicateProfile(profile.id) { selection = .profile(id) }
                    }
                    Button("Delete Profile…", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
    }

    private var list: some View {
        List {
            if search.isEmpty {
                ForEach($profile.mappings) { $mapping in
                    row($mapping)
                }
                .onMove { profile.mappings.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { profile.mappings.remove(atOffsets: $0) }
            } else {
                ForEach($profile.mappings) { $mapping in
                    if matches(mapping) { row($mapping) }
                }
            }
        }
        .listStyle(.inset)
    }

    private func row(_ mapping: Binding<Mapping>) -> some View {
        let value = mapping.wrappedValue
        return HStack(spacing: 12) {
            Toggle("", isOn: mapping.enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(value.name.isEmpty ? value.action.description : value.name)
                    .fontWeight(.medium)
                Text(value.trigger.description).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Text(value.action.description)
                .font(.system(.callout, design: .monospaced))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
            Button("Edit") { editing = value }
        }
        .opacity(value.enabled ? 1 : 0.5)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { editing = value }
        .contextMenu {
            Button("Edit…") { editing = value }
            Button("Duplicate") {
                var copy = value
                copy.id = UUID()
                copy.enabled = false
                if let index = profile.mappings.firstIndex(where: { $0.id == value.id }) {
                    profile.mappings.insert(copy, at: index + 1)
                }
            }
            Button("Delete", role: .destructive) {
                profile.mappings.removeAll { $0.id == value.id }
            }
        }
    }

    private func matches(_ mapping: Mapping) -> Bool {
        let haystack = [mapping.name, mapping.trigger.description, mapping.action.description].joined(separator: " ")
        return haystack.localizedCaseInsensitiveContains(search)
    }

    private func newMapping() {
        editing = Mapping(trigger: Trigger(.button(number: 4, click: .single)), action: .builtin(.undo))
    }

    private func upsert(_ mapping: Mapping) {
        if let index = profile.mappings.firstIndex(where: { $0.id == mapping.id }) {
            profile.mappings[index] = mapping
        } else {
            profile.mappings.append(mapping)
        }
    }
}
