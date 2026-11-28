import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

// MARK: - App-level actions (wired up by AppDelegate)

enum AppActions {
    static var hideWindow: () -> Void = {}
    static var openSettings: () -> Void = {}
    static var clearHistory: () -> Void = {}
    static var togglePause: () -> Void = {}
    /// true = temporarily unregister global hotkeys (while recording a new shortcut).
    static var suspendHotKeys: (Bool) -> Void = { _ in }
}

// MARK: - Design tokens

enum Theme {
    static let hairline = Color.primary.opacity(0.08)
    static let border = Color.primary.opacity(0.10)
    static let subtleFill = Color.primary.opacity(0.04)
    static let hoverFill = Color.primary.opacity(0.05)
    static let selectedFill = Color.primary.opacity(0.09)
    static let selectedBorder = Color.primary.opacity(0.18)
    static let radius: CGFloat = 10
    static let quick = Animation.easeOut(duration: 0.14)
}

// MARK: - Formatting helpers

enum Format {
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func day(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    static func looksLikeCode(_ text: String) -> Bool {
        let sample = String(text.prefix(600))
        if sample.isEmpty { return false }
        let symbolSet: Set<Character> = ["{", "}", "[", "]", "(", ")", ";", "=", "<", ">", "$", "#", "|", "&", "*", "/", "\\"]
        let symbols = sample.reduce(0) { $0 + (symbolSet.contains($1) ? 1 : 0) }
        let lines = sample.split(separator: "\n", omittingEmptySubsequences: true).count
        let keywords = ["func ", "let ", "var ", "const ", "import ", "def ", "class ", "return ", "=>",
                        "#include", "SELECT ", "public ", "private ", "if (", "</", "fn ", "package ", "#!/"]
        if keywords.contains(where: { sample.contains($0) }) && (lines > 1 || symbols >= 2) { return true }
        let ratio = Double(symbols) / Double(sample.count)
        return lines > 1 && ratio > 0.06
    }

    static func previewText(for item: ClipItem) -> String {
        switch item.kind {
        case .file:
            let names = item.paths.map { ($0 as NSString).lastPathComponent }
            if names.isEmpty { return item.preview }
            if names.count == 1 { return names[0] }
            return "\(names.count) files — " + names.prefix(4).joined(separator: ", ") + (names.count > 4 ? "…" : "")
        case .image:
            return item.preview.isEmpty ? "Image" : item.preview
        case .text, .link:
            let trimmed = item.preview.trimmingCharacters(in: .whitespacesAndNewlines)
            return String(trimmed.prefix(500))
        }
    }
}

// MARK: - Thumbnails

final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 300
    }

    func cached(for item: ClipItem) -> NSImage? {
        cache.object(forKey: ThumbnailCache.key(for: item) as NSString)
    }

    private static func key(for item: ClipItem) -> String {
        switch item.kind {
        case .image: return "img:" + (item.imageFile ?? "\(item.id)")
        case .file: return "file:" + (item.paths.first ?? "\(item.id)")
        case .text, .link: return "none:\(item.id)"
        }
    }

    func thumbnail(for item: ClipItem) async -> NSImage? {
        let key = ThumbnailCache.key(for: item) as NSString
        if let hit = cache.object(forKey: key) { return hit }

        let image: NSImage? = await withCheckedContinuation { (continuation: CheckedContinuation<NSImage?, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                switch item.kind {
                case .image:
                    guard let file = item.imageFile else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let url = Database.imagesDir.appendingPathComponent(file)
                    continuation.resume(returning: ThumbnailCache.render(url: url, maxPixel: 128))
                case .file:
                    guard let path = item.paths.first else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let url = URL(fileURLWithPath: path)
                    let isImage = UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
                    if isImage, let thumb = ThumbnailCache.render(url: url, maxPixel: 128) {
                        continuation.resume(returning: thumb)
                    } else {
                        DispatchQueue.main.async {
                            continuation.resume(returning: NSWorkspace.shared.icon(forFile: path))
                        }
                    }
                case .text, .link:
                    continuation.resume(returning: nil)
                }
            }
        }
        if let image = image { cache.setObject(image, forKey: key) }
        return image
    }

    static func render(url: URL, maxPixel: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}

// MARK: - Root

struct RootView: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(store: store, settings: settings)
                .frame(width: 210)
            Rectangle()
                .fill(Theme.hairline)
                .frame(width: 1)
            VStack(spacing: 0) {
                TopBarView(store: store, settings: settings)
                Rectangle()
                    .fill(Theme.hairline)
                    .frame(height: 1)
                HistoryListView(store: store, settings: settings)
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
        .overlay(alignment: .bottom) {
            ToastView(message: store.toast)
                .padding(.bottom, 18)
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: store.toast)
        .frame(minWidth: 720, minHeight: 440)
        .ignoresSafeArea(.container, edges: .top)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @ObservedObject var store: Store
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Room for the traffic-light buttons.
            Spacer().frame(height: 46)

            HStack(spacing: 9) {
                LogoMark()
                    .frame(width: 22, height: 22)
                Text("CLIPSTACK")
                    .font(.system(size: 12.5, weight: .bold))
                    .tracking(1.6)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 18)

            Text("LIBRARY")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 18)
                .padding(.bottom, 6)

            VStack(spacing: 2) {
                ForEach(SidebarFilter.mainGroup) { filter in
                    SidebarRow(filter: filter, isSelected: store.filter == filter) {
                        store.filter = filter
                    }
                }
            }
            .padding(.horizontal, 8)

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

            VStack(spacing: 2) {
                SidebarRow(filter: .recent, isSelected: store.filter == .recent) {
                    store.filter = .recent
                }
                SidebarRow(filter: .iphone, isSelected: store.filter == .iphone) {
                    store.filter = .iphone
                }
            }
            .padding(.horizontal, 8)

            Spacer(minLength: 12)

            Button {
                AppActions.togglePause()
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(settings.paused ? Color.orange : Color.green)
                        .frame(width: 7, height: 7)
                        .shadow(color: (settings.paused ? Color.orange : Color.green).opacity(0.6), radius: 3)
                    Text(settings.paused ? "Paused" : "Monitoring")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text(settings.paused ? "Resume" : "Pause")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.subtleFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(settings.paused ? "Monitoring is paused. Click to resume." : "CLIPSTACK is saving everything you copy. Click to pause.")
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct LogoMark: View {
    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.28, style: .continuous)
                    .fill(Color.primary)
                VStack(spacing: s * 0.09) {
                    Capsule().fill(Color(nsColor: .windowBackgroundColor)).frame(width: s * 0.52, height: s * 0.1)
                    Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.65)).frame(width: s * 0.52, height: s * 0.1)
                    Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.35)).frame(width: s * 0.52, height: s * 0.1)
                }
            }
        }
    }
}

struct SidebarRow: View {
    let filter: SidebarFilter
    let isSelected: Bool
    let action: () -> Void
    // Plain State storage (no @State macro, so it builds without Xcode).
    var hoveringStorage = State<Bool>(initialValue: false)
    private var hovering: Bool {
        get { hoveringStorage.wrappedValue }
        nonmutating set { hoveringStorage.wrappedValue = newValue }
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: filter.symbol)
                    .font(.system(size: 12.5, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                Text(filter.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Theme.selectedFill : (hovering ? Theme.hoverFill : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.quick, value: hovering)
        .animation(Theme.quick, value: isSelected)
    }
}

// MARK: - Top bar

struct TopBarView: View {
    @ObservedObject var store: Store
    @ObservedObject var settings: AppSettings
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("Search clipboard history", text: $store.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .focused($searchFocused)
                if !store.query.isEmpty {
                    Button {
                        store.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Theme.subtleFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(searchFocused ? Theme.selectedBorder : Theme.border, lineWidth: 1)
            )
            .animation(Theme.quick, value: searchFocused)

            Text(countLabel)
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()

            if store.selection.count > 1 {
                Button {
                    store.deleteSelected()
                } label: {
                    Text("Delete \(store.selection.count)")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.red.opacity(0.12))
                        )
                        .foregroundStyle(Color.red)
                }
                .buttonStyle(.plain)
                .help("Delete the selected items")
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }

            IconButton(symbol: settings.paused ? "play.fill" : "pause.fill",
                       help: settings.paused ? "Resume monitoring" : "Pause monitoring") {
                AppActions.togglePause()
            }
            IconButton(symbol: "gearshape", help: "Settings (⌘,)") {
                AppActions.openSettings()
            }
            IconButton(symbol: "trash", help: "Clear history…") {
                AppActions.clearHistory()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .frame(height: 60)
        .animation(Theme.quick, value: store.selection.count > 1)
        .onChange(of: store.focusTick) { _, _ in
            focusSearch()
        }
        .onAppear {
            focusSearch()
        }
    }

    private var countLabel: String {
        let n = store.total
        let noun = n == 1 ? "item" : "items"
        if n > store.items.count {
            return "\(store.items.count) of \(n) \(noun)"
        }
        return "\(n) \(noun)"
    }

    private func focusSearch() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            searchFocused = true
        }
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    // Plain State storage (no @State macro, so it builds without Xcode).
    var hoveringStorage = State<Bool>(initialValue: false)
    private var hovering: Bool {
        get { hoveringStorage.wrappedValue }
        nonmutating set { hoveringStorage.wrappedValue = newValue }
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .frame(width: 30, height: 28)
                .foregroundStyle(hovering ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(hovering ? Theme.hoverFill : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
        .animation(Theme.quick, value: hovering)
    }
}

// MARK: - History list

struct HistoryListView: View {
    @ObservedObject var store: Store
    @ObservedObject var settings: AppSettings

    var body: some View {
        Group {
            if store.items.isEmpty {
                EmptyStateView(store: store, settings: settings)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(Array(store.items.enumerated()), id: \.element.id) { index, item in
                                ClipRow(
                                    item: item,
                                    isSelected: store.isSelected(item, at: index),
                                    isCursor: index == store.cursor,
                                    onSingleClick: {
                                        let flags = NSEvent.modifierFlags
                                        store.click(item,
                                                    command: flags.contains(.command),
                                                    shift: flags.contains(.shift))
                                    },
                                    onDoubleClick: {
                                        if store.copy(item) { AppActions.hideWindow() }
                                    },
                                    onCopy: { _ = store.copy(item) },
                                    onPin: { store.togglePin(item) },
                                    onDelete: { store.delete(ids: [item.id]) }
                                )
                                .id(item.id)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                    }
                    .onChange(of: store.cursor) { _, newValue in
                        guard store.items.indices.contains(newValue) else { return }
                        let id = store.items[newValue].id
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(id)
                        }
                    }
                    .onChange(of: store.focusTick) { _, _ in
                        if let first = store.items.first {
                            proxy.scrollTo(first.id, anchor: .top)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EmptyStateView: View {
    @ObservedObject var store: Store
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.subtleFill)
                    .frame(width: 56, height: 56)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.system(size: 15, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            if settings.paused {
                Button("Resume Monitoring") { AppActions.togglePause() }
                    .controlSize(.regular)
                    .padding(.top, 4)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var isSearching: Bool {
        !store.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var symbol: String {
        if isSearching { return "magnifyingglass" }
        return store.filter == .all ? "doc.on.clipboard" : store.filter.symbol
    }

    private var title: String {
        if isSearching { return "No results" }
        switch store.filter {
        case .all: return "Your clipboard history is empty"
        case .pinned: return "No pinned items"
        case .text: return "No text yet"
        case .links: return "No links yet"
        case .images: return "No images yet"
        case .files: return "No files yet"
        case .recent: return "Nothing copied in the last 24 hours"
        case .iphone: return "Nothing from your iPhone yet"
        }
    }

    private var subtitle: String {
        if isSearching { return "Nothing matches “\(store.query)”. Try a different word, URL or snippet." }
        if settings.paused { return "Monitoring is paused — new copies are not being saved." }
        switch store.filter {
        case .all: return "Copy anything with ⌘C in any app. CLIPSTACK saves it automatically, even when this window is closed."
        case .pinned: return "Hover an item and click the pin, or press ⌘P, to keep it forever."
        case .iphone: return "Copy something on your iPhone. With the same Apple ID, Wi-Fi, Bluetooth and Handoff on, it reaches this Mac’s clipboard and CLIPSTACK saves it."
        default: return "Items of this type appear here as soon as you copy them."
        }
    }
}

// MARK: - Row

struct ClipRow: View {
    let item: ClipItem
    let isSelected: Bool
    let isCursor: Bool
    let onSingleClick: () -> Void
    let onDoubleClick: () -> Void
    let onCopy: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void

    // Plain State storage (no @State macro, so it builds without Xcode).

    var hoveringStorage = State<Bool>(initialValue: false)

    private var hovering: Bool {

        get { hoveringStorage.wrappedValue }

        nonmutating set { hoveringStorage.wrappedValue = newValue }

    }
    var body: some View {
        let text = Format.previewText(for: item)
        let code = (item.kind == .text) && Format.looksLikeCode(item.preview)

        HStack(alignment: .center, spacing: 12) {
            ThumbnailView(item: item)
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 5) {
                Text(text)
                    .font(code ? Font.system(size: 12, weight: .regular, design: .monospaced) : Font.system(size: 13))
                    .foregroundStyle(.primary)
                    .lineLimit(code ? 4 : 3)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    KindPill(kind: item.kind)
                    if let app = item.app, !app.isEmpty {
                        Text(app)
                            .lineLimit(1)
                        Text("·").foregroundStyle(.tertiary)
                    }
                    Text("\(Format.time(item.created)) · \(Format.day(item.created))")
                        .lineLimit(1)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }

            ZStack(alignment: .trailing) {
                if hovering {
                    HStack(spacing: 4) {
                        RowAction(symbol: "doc.on.doc", help: "Copy to clipboard", action: onCopy)
                        RowAction(symbol: item.pinned ? "pin.slash" : "pin",
                                  help: item.pinned ? "Unpin" : "Pin", action: onPin)
                        RowAction(symbol: "trash", help: "Delete", action: onDelete)
                    }
                    .transition(.opacity)
                } else if item.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(35))
                        .transition(.opacity)
                }
            }
            .frame(minWidth: 24, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(isSelected ? Theme.selectedFill : (hovering ? Theme.hoverFill : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .strokeBorder(isSelected ? Theme.selectedBorder : (hovering ? Theme.hairline : Color.clear),
                              lineWidth: 1)
        )
        .overlay(alignment: .leading) {
            if isCursor && isSelected {
                Capsule()
                    .fill(Color.primary.opacity(0.75))
                    .frame(width: 3, height: 18)
                    .offset(x: 1)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { onDoubleClick() }
        .simultaneousGesture(TapGesture().onEnded { onSingleClick() })
        .animation(Theme.quick, value: hovering)
        .animation(Theme.quick, value: isSelected)
        .contextMenu {
            Button("Copy") { onCopy() }
            Button(item.pinned ? "Unpin" : "Pin") { onPin() }
            if item.kind == .file, let path = item.paths.first {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
            if item.kind == .link {
                Button("Open Link") {
                    var raw = item.preview.trimmingCharacters(in: .whitespacesAndNewlines)
                    if raw.lowercased().hasPrefix("www.") { raw = "https://" + raw }
                    if raw.contains("@") && !raw.contains("://") && !raw.lowercased().hasPrefix("mailto:") {
                        raw = "mailto:" + raw
                    }
                    if let url = URL(string: raw) { NSWorkspace.shared.open(url) }
                }
            }
            Divider()
            Button("Delete", role: .destructive) { onDelete() }
        }
    }
}

struct KindPill: View {
    let kind: ClipKind

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: kind.symbol)
                .font(.system(size: 8.5, weight: .semibold))
            Text(kind.label.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.4)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
        .foregroundStyle(.secondary)
    }
}

struct RowAction: View {
    let symbol: String
    let help: String
    let action: () -> Void
    // Plain State storage (no @State macro, so it builds without Xcode).
    var hoveringStorage = State<Bool>(initialValue: false)
    private var hovering: Bool {
        get { hoveringStorage.wrappedValue }
        nonmutating set { hoveringStorage.wrappedValue = newValue }
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .frame(width: 26, height: 24)
                .foregroundStyle(hovering ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hovering ? Color.primary.opacity(0.10) : Color.primary.opacity(0.04))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
    }
}

struct ThumbnailView: View {
    let item: ClipItem
    // Plain State storage (no @State macro, so it builds without Xcode).
    var imageStorage = State<NSImage?>(initialValue: nil)
    private var image: NSImage? {
        get { imageStorage.wrappedValue }
        nonmutating set { imageStorage.wrappedValue = newValue }
    }
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.subtleFill)
            if let image = image {
                if item.kind == .image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(4)
                }
            } else {
                Image(systemName: item.kind.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
        .task(id: item.id) {
            guard item.kind == .image || item.kind == .file else {
                image = nil
                return
            }
            if let hit = ThumbnailCache.shared.cached(for: item) {
                image = hit
                return
            }
            image = await ThumbnailCache.shared.thumbnail(for: item)
        }
    }
}

struct ToastView: View {
    let message: String?

    var body: some View {
        Group {
            if let message = message {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                    Text(message)
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(Color(nsColor: .textBackgroundColor))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.primary.opacity(0.92)))
                .shadow(color: Color.black.opacity(0.18), radius: 12, y: 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gearshape") }
            ClipboardSettingsTab()
                .tabItem { Label("Clipboard", systemImage: "doc.on.clipboard") }
            PrivacySettingsTab()
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
            ShortcutSettingsTab()
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
        }
        .frame(width: 580, height: 560)
    }
}

struct GeneralSettingsTab: View {
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        Form {
            Section {
                Toggle("Launch at Login", isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.setLaunchAtLogin($0) }
                ))
                if !settings.launchStatusMessage.isEmpty {
                    Text(settings.launchStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle("Start monitoring automatically", isOn: $settings.startMonitoring)
                Toggle("Keep running when window closes", isOn: $settings.keepRunning)
                if !settings.keepRunning {
                    Text("Closing the history window will quit CLIPSTACK and stop clipboard monitoring.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Startup")
            }

            Section {
                Picker("Default theme", selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.label).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Appearance")
            }

            Section {
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(settings.paused ? Color.orange : Color.green)
                            .frame(width: 7, height: 7)
                        Text(settings.paused ? "Paused" : "Monitoring")
                    }
                }
                LabeledContent("Version") {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                }
            } header: {
                Text("About")
            }
        }
        .formStyle(.grouped)
        .onAppear { settings.refreshLaunchStatus() }
    }
}

struct ClipboardSettingsTab: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var store = Store.shared

    var body: some View {
        Form {
            Section {
                Picker("Maximum history size", selection: $settings.maxItems) {
                    Text("100 items").tag(100)
                    Text("500 items").tag(500)
                    Text("1,000 items").tag(1000)
                    Text("5,000 items").tag(5000)
                    Text("10,000 items").tag(10000)
                    Text("Unlimited").tag(0)
                }
                Picker("Automatically delete items older than", selection: $settings.retentionDays) {
                    Text("Never").tag(0)
                    Text("1 day").tag(1)
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                }
                Text("Pinned items are never deleted by these limits.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("History")
            }

            Section {
                Toggle("Prevent duplicate entries", isOn: $settings.preventDuplicates)
                Text("Copying something that is already in history moves it to the top instead of adding a copy.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Monitor images", isOn: $settings.monitorImages)
                Toggle("Monitor files copied in Finder", isOn: $settings.monitorFiles)
                Toggle("Save copies from iPhone / iPad (Universal Clipboard)", isOn: $settings.monitorUniversal)
                Text("Needs the same Apple ID on both devices, Wi-Fi and Bluetooth on, and Handoff enabled (Mac: System Settings › General › AirDrop & Handoff; iPhone: Settings › General › AirPlay & Continuity). Items arrive only while the Mac is awake and nearby.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Capture")
            }

            Section {
                LabeledContent("Items stored") {
                    Text("\(store.totalStored)")
                        .monospacedDigit()
                }
                LabeledContent("Location") {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Database.baseDir])
                    }
                }
            } header: {
                Text("Storage")
            }
        }
        .formStyle(.grouped)
    }
}

struct PrivacySettingsTab: View {
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        Form {
            Section {
                Toggle("Pause monitoring", isOn: $settings.paused)
                Toggle("Filter sensitive content", isOn: $settings.sensitiveFilter)
                Text("Skips text that looks like private keys, AWS / GitHub / Slack / sk- API keys, JWTs and card numbers (Luhn-checked).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Clear All History…", role: .destructive) {
                    AppActions.clearHistory()
                }
            } header: {
                Text("Protection")
            }

            Section {
                if settings.excludedBundleIDs.isEmpty {
                    Text("No excluded applications.")
                        .foregroundStyle(.secondary)
                }
                ForEach(settings.excludedBundleIDs, id: \.self) { bundleID in
                    ExcludedAppRow(bundleID: bundleID) {
                        settings.removeExcluded(bundleID)
                    }
                }
                HStack {
                    Button("Add Application…") { addApplication() }
                    Spacer()
                    Button("Restore Defaults") { settings.restoreDefaultExclusions() }
                }
            } header: {
                Text("Excluded applications")
            } footer: {
                Text("Nothing is saved while one of these apps is in front.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    PrivacyNote(symbol: "timer",
                                text: "macOS has no “clipboard changed” notification. CLIPSTACK checks the pasteboard’s change counter about three times per second and only reads the contents when it changes. Several copies made faster than that can be merged into the last one.")
                    PrivacyNote(symbol: "hand.raised",
                                text: "Recent macOS versions may ask whether CLIPSTACK may read content pasted from other apps, or list it under Privacy & Security › Paste from Other Apps. Choose Allow so history can be saved. CLIPSTACK never tries to bypass these prompts.")
                    PrivacyNote(symbol: "eye.slash",
                                text: "Items marked concealed or transient by password managers (nspasteboard.org markers) are always skipped.")
                    PrivacyNote(symbol: "lock.laptopcomputer",
                                text: "History is stored only on this Mac in ~/Library/Application Support/ClipStack. There is no network access, no cloud sync, no analytics and no tracking.")
                    PrivacyNote(symbol: "externaldrive",
                                text: "The database is not encrypted, but it is readable only by your user account (permissions 0600). Turn on FileVault to encrypt it at rest.")
                }
                .padding(.vertical, 2)
            } header: {
                Text("How macOS clipboard privacy works")
            }
        }
        .formStyle(.grouped)
    }

    private func addApplication() {
        let panel = NSOpenPanel()
        panel.title = "Exclude Applications"
        panel.prompt = "Exclude"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK {
            for url in panel.urls {
                if let bundleID = Bundle(url: url)?.bundleIdentifier {
                    settings.addExcluded(bundleID)
                }
            }
        }
    }
}

struct PrivacyNote: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ExcludedAppRow: View {
    let bundleID: String
    let onRemove: () -> Void

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        HStack(spacing: 10) {
            if let url = url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 22, height: 22)
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: 16))
                    .frame(width: 22, height: 22)
                    .foregroundStyle(.tertiary)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? bundleID)
                    .font(.system(size: 12.5))
                Text(url == nil ? "\(bundleID) · not installed" : bundleID)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                onRemove()
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove from excluded applications")
        }
    }
}

struct ShortcutSettingsTab: View {
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        Form {
            Section {
                ShortcutRecorderRow(title: "Open clipboard history",
                                    shortcut: $settings.openShortcut,
                                    defaultValue: Shortcut.defaultOpen,
                                    other: settings.pauseShortcut)
                ShortcutRecorderRow(title: "Pause / resume monitoring",
                                    shortcut: $settings.pauseShortcut,
                                    defaultValue: Shortcut.defaultPause,
                                    other: settings.openShortcut)
                if !settings.shortcutIssue.isEmpty {
                    Text(settings.shortcutIssue)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Global shortcuts")
            } footer: {
                Text("⌘⇧V replaces “Paste and Match Style” in some apps (Pages, Mail, Notes…) while CLIPSTACK is running. Record a different shortcut if you rely on it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                KeyHint(keys: "↑ ↓", text: "Move selection")
                KeyHint(keys: "↩", text: "Copy selected item and close")
                KeyHint(keys: "⎋", text: "Close window")
                KeyHint(keys: "⌫", text: "Delete selected (when search is empty, or with ⌘)")
                KeyHint(keys: "⌘P", text: "Pin / unpin")
                KeyHint(keys: "⌘ / ⇧ click", text: "Select multiple items")
                KeyHint(keys: "Double-click", text: "Copy and close")
            } header: {
                Text("In the history window")
            }
        }
        .formStyle(.grouped)
    }
}

struct KeyHint: View {
    let keys: String
    let text: String

    var body: some View {
        LabeledContent(text) {
            Text(keys)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
    }
}

struct ShortcutRecorderRow: View {
    let title: String
    @Binding var shortcut: Shortcut
    let defaultValue: Shortcut
    let other: Shortcut

    // Plain State storage (no @State macro, so it builds without Xcode).

    var recordingStorage = State<Bool>(initialValue: false)

    private var recording: Bool {

        get { recordingStorage.wrappedValue }

        nonmutating set { recordingStorage.wrappedValue = newValue }

    }
    // Plain State storage (no @State macro, so it builds without Xcode).
    var monitorStorage = State<Any?>(initialValue: nil)
    private var monitor: Any? {
        get { monitorStorage.wrappedValue }
        nonmutating set { monitorStorage.wrappedValue = newValue }
    }
    // Plain State storage (no @State macro, so it builds without Xcode).
    var messageStorage = State<String?>(initialValue: nil)
    private var message: String? {
        get { messageStorage.wrappedValue }
        nonmutating set { messageStorage.wrappedValue = newValue }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(recording ? "Type shortcut…" : shortcut.display)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(recording ? HierarchicalShapeStyle.secondary : HierarchicalShapeStyle.primary)
                    .frame(minWidth: 96)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(recording ? 0.10 : 0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(recording ? 0.30 : 0.10), lineWidth: 1)
                    )
                Button(recording ? "Cancel" : "Record") {
                    if recording { stopRecording() } else { startRecording() }
                }
                Button("Reset") {
                    stopRecording()
                    message = nil
                    shortcut = defaultValue
                }
                .disabled(shortcut == defaultValue && !recording)
            }
            if let message = message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if recording {
                Text("Press the new shortcut. Use ⌘, ⌃ or ⌥. Press Esc to cancel.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        guard monitor == nil else { return }
        message = nil
        recording = true
        AppActions.suspendHotKeys(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func stopRecording() {
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
        if recording {
            recording = false
            AppActions.suspendHotKeys(false)
        }
    }

    private func handle(_ event: NSEvent) {
        if event.keyCode == 53 { // Esc
            stopRecording()
            return
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command) || flags.contains(.control) || flags.contains(.option) else {
            message = "Include at least one of ⌘, ⌃ or ⌥."
            return
        }
        let candidate = Shortcut(keyCode: UInt32(event.keyCode), modifiers: Shortcut.carbonFlags(from: flags))
        if candidate.isReserved {
            message = "\(candidate.display) is reserved by macOS or standard editing. Choose another."
            return
        }
        if candidate == other {
            message = "\(candidate.display) is already used by the other CLIPSTACK shortcut."
            return
        }
        message = nil
        stopRecording()
        shortcut = candidate
    }
}
