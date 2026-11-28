import Foundation
import AppKit
import Combine
import ImageIO

/// View model shared by the main window, the menu bar and the clipboard monitor.
/// All state is mutated on the main thread.
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var items: [ClipItem] = []
    /// Number of rows matching the current filter + search (may exceed `items.count`, which is capped).
    @Published private(set) var total: Int = 0

    @Published var filter: SidebarFilter = .all {
        didSet {
            guard oldValue != filter else { return }
            cursor = 0
            selection = []
            anchor = nil
            reload()
        }
    }

    @Published var query: String = "" {
        didSet {
            guard oldValue != query else { return }
            cursor = 0
            reload()
        }
    }

    /// Index into `items` of the keyboard cursor.
    @Published var cursor: Int = 0
    /// Selected item ids (multi-select).
    @Published var selection: Set<Int64> = []
    /// Bumped to ask the search field to take focus.
    @Published var focusTick: Int = 0
    @Published var toast: String?

    private var anchor: Int64?
    private var toastToken = 0
    private var maintenanceTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private let db = Database.shared
    private let ioQueue = DispatchQueue(label: "com.nileshhaldar.clipstack.io", qos: .utility)

    static let listLimit = 400

    private init() {}

    /// Call once at launch.
    func start() {
        enforceLimits()
        reload()
        cleanupOrphans()

        let settings = AppSettings.shared
        Publishers.Merge(
            settings.$maxItems.dropFirst().map { _ in () },
            settings.$retentionDays.dropFirst().map { _ in () }
        )
        .debounce(for: .milliseconds(500), scheduler: DispatchQueue.main)
        .sink { [weak self] _ in
            guard let self = self else { return }
            self.enforceLimits()
            self.reload()
        }
        .store(in: &cancellables)

        let timer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in
            self?.runMaintenance()
        }
        timer.tolerance = 120
        RunLoop.main.add(timer, forMode: .common)
        maintenanceTimer = timer
    }

    private func runMaintenance() {
        enforceLimits()
        reload()
        cleanupOrphans()
    }

    // MARK: - Loading

    func reload() {
        items = db.fetch(filter: filter, query: query, limit: Store.listLimit)
        total = db.count(filter: filter, query: query)
        if items.isEmpty {
            cursor = 0
        } else if cursor >= items.count {
            cursor = items.count - 1
        } else if cursor < 0 {
            cursor = 0
        }
        if !selection.isEmpty {
            let ids = Set(items.map { $0.id })
            let kept = selection.intersection(ids)
            if kept != selection { selection = kept }
        }
    }

    var currentItem: ClipItem? {
        items.indices.contains(cursor) ? items[cursor] : nil
    }

    var totalStored: Int { db.countAll() }

    // MARK: - Ingest

    func ingest(_ capture: Capture) {
        switch capture.kind {
        case .image:
            guard let data = capture.imageData else { return }
            let sourceType = capture.imageType ?? "png"
            let app = capture.app
            let bundle = capture.bundle
            let dir = Database.imagesDir
            ioQueue.async { [weak self] in
                var output = data
                var ext = sourceType
                if sourceType == "tiff" {
                    if let rep = NSBitmapImageRep(data: data),
                       let png = rep.representation(using: .png, properties: [:]) {
                        output = png
                        ext = "png"
                    } else {
                        return
                    }
                }
                let hash = Hash.sha256(output)
                let name = "\(hash).\(ext)"
                let url = dir.appendingPathComponent(name)
                let fm = FileManager.default
                if fm.fileExists(atPath: url.path) {
                    // Refresh mtime so orphan cleanup doesn't remove it before commit.
                    try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
                } else {
                    do {
                        try output.write(to: url, options: .atomic)
                        _ = chmod(url.path, 0o600)
                    } catch {
                        NSLog("CLIPSTACK: failed to write image: \(error.localizedDescription)")
                        return
                    }
                }
                var description = "Image"
                if let source = CGImageSourceCreateWithData(output as CFData, nil),
                   let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
                   let w = props[kCGImagePropertyPixelWidth as String] as? Int,
                   let h = props[kCGImagePropertyPixelHeight as String] as? Int {
                    description = "Image · \(w) × \(h) · \(ext.uppercased())"
                } else {
                    description = "Image · \(ext.uppercased())"
                }
                DispatchQueue.main.async {
                    self?.commit(kind: .image, text: description, hash: hash, app: app, bundle: bundle,
                                 file: name, paths: [], rtf: nil, imgType: ext)
                }
            }

        case .text, .link:
            guard let text = capture.text else { return }
            let hash = Hash.sha256("t:" + text)
            commit(kind: capture.kind, text: text, hash: hash, app: capture.app, bundle: capture.bundle,
                   file: nil, paths: [], rtf: capture.rtf, imgType: nil)

        case .file:
            guard !capture.paths.isEmpty else { return }
            let joined = capture.paths.joined(separator: "\n")
            let hash = Hash.sha256("f:" + joined)
            commit(kind: .file, text: joined, hash: hash, app: capture.app, bundle: capture.bundle,
                   file: nil, paths: capture.paths, rtf: nil, imgType: nil)
        }
    }

    private func commit(kind: ClipKind, text: String?, hash: String, app: String?, bundle: String?,
                        file: String?, paths: [String], rtf: Data?, imgType: String?) {
        let now = Date()
        if AppSettings.shared.preventDuplicates, let existing = db.idForHash(hash) {
            db.touch(id: existing, created: now, app: app, bundle: bundle)
        } else {
            db.insert(kind: kind, text: text, hash: hash, app: app, bundle: bundle, created: now,
                      file: file, paths: paths, rtf: rtf, imgType: imgType)
        }
        enforceLimits()
        reload()
    }

    // MARK: - Limits & cleanup

    func enforceLimits() {
        let settings = AppSettings.shared
        var removed = 0
        if settings.retentionDays > 0 {
            let cutoff = Date().addingTimeInterval(-Double(settings.retentionDays) * 86_400)
            removed += db.deleteUnpinned(olderThan: cutoff)
        }
        if settings.maxItems > 0 {
            removed += db.trimUnpinned(keep: settings.maxItems)
        }
        if removed > 0 { cleanupOrphans() }
    }

    /// Removes image files no row references any more (ignores files younger than 30 s,
    /// which may belong to a capture that is still being committed).
    func cleanupOrphans() {
        let referenced = db.referencedImageFiles()
        let dir = Database.imagesDir
        ioQueue.async {
            let fm = FileManager.default
            guard let files = try? fm.contentsOfDirectory(at: dir,
                                                          includingPropertiesForKeys: [.contentModificationDateKey],
                                                          options: [.skipsHiddenFiles]) else { return }
            let cutoff = Date().addingTimeInterval(-30)
            for url in files where !referenced.contains(url.lastPathComponent) {
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    ?? Date.distantPast
                if modified < cutoff {
                    try? fm.removeItem(at: url)
                }
            }
        }
    }

    // MARK: - Copy back to the clipboard

    /// Restores the item to the system clipboard. Never pastes automatically.
    @discardableResult
    func copy(_ item: ClipItem) -> Bool {
        let pasteboard = NSPasteboard.general
        switch item.kind {
        case .text, .link:
            guard let text = db.fullText(id: item.id) else {
                flash("Item not found")
                return false
            }
            let rtf = item.hasRTF ? db.rtf(id: item.id) : nil
            if let rtf = rtf {
                pasteboard.declareTypes([.string, .rtf], owner: nil)
                pasteboard.setString(text, forType: .string)
                pasteboard.setData(rtf, forType: .rtf)
            } else {
                pasteboard.declareTypes([.string], owner: nil)
                pasteboard.setString(text, forType: .string)
            }

        case .image:
            guard let file = item.imageFile,
                  let data = try? Data(contentsOf: Database.imagesDir.appendingPathComponent(file)) else {
                flash("Image file is missing")
                return false
            }
            let primary: NSPasteboard.PasteboardType = item.imageType == "jpeg"
                ? NSPasteboard.PasteboardType("public.jpeg")
                : .png
            let tiff = NSBitmapImageRep(data: data)?.tiffRepresentation
            if let tiff = tiff {
                pasteboard.declareTypes([primary, .tiff], owner: nil)
                pasteboard.setData(data, forType: primary)
                pasteboard.setData(tiff, forType: .tiff)
            } else {
                pasteboard.declareTypes([primary], owner: nil)
                pasteboard.setData(data, forType: primary)
            }

        case .file:
            let fm = FileManager.default
            let urls = item.paths
                .filter { fm.fileExists(atPath: $0) }
                .map { URL(fileURLWithPath: $0) as NSURL }
            guard !urls.isEmpty else {
                flash("File no longer exists")
                return false
            }
            pasteboard.clearContents()
            pasteboard.writeObjects(urls)
        }
        ClipboardMonitor.shared.ignoreCount = pasteboard.changeCount
        flash("Copied")
        return true
    }

    func copyCurrent() -> Bool {
        guard let item = currentItem else { return false }
        return copy(item)
    }

    // MARK: - Toast

    func flash(_ message: String) {
        toastToken += 1
        let token = toastToken
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            guard let self = self, self.toastToken == token else { return }
            self.toast = nil
        }
    }

    // MARK: - Selection

    func move(_ delta: Int) {
        guard !items.isEmpty else { return }
        let next = max(0, min(items.count - 1, cursor + delta))
        cursor = next
        let id = items[next].id
        selection = [id]
        anchor = id
    }

    func click(_ item: ClipItem, command: Bool, shift: Bool) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        if shift, let anchorID = anchor, let anchorIndex = items.firstIndex(where: { $0.id == anchorID }) {
            let lower = min(anchorIndex, index)
            let upper = max(anchorIndex, index)
            let ids = items[lower...upper].map { $0.id }
            selection = command ? selection.union(ids) : Set(ids)
        } else if command {
            if selection.isEmpty, let current = currentItem, current.id != item.id {
                selection.insert(current.id)
            }
            if selection.contains(item.id) {
                selection.remove(item.id)
            } else {
                selection.insert(item.id)
            }
            anchor = item.id
        } else {
            selection = [item.id]
            anchor = item.id
        }
        cursor = index
    }

    func isSelected(_ item: ClipItem, at index: Int) -> Bool {
        if selection.isEmpty { return index == cursor }
        return selection.contains(item.id)
    }

    // MARK: - Mutations

    func togglePin(_ item: ClipItem) {
        db.setPinned(id: item.id, pinned: !item.pinned)
        reload()
        flash(item.pinned ? "Unpinned" : "Pinned")
    }

    func togglePinCurrent() {
        if let item = currentItem { togglePin(item) }
    }

    func delete(ids: [Int64]) {
        guard !ids.isEmpty else { return }
        let firstIndex = items.firstIndex(where: { ids.contains($0.id) }) ?? cursor
        let removed = db.delete(ids: ids)
        selection.subtract(ids)
        reload()
        if !items.isEmpty {
            cursor = min(max(0, firstIndex), items.count - 1)
        }
        cleanupOrphans()
        if removed > 0 {
            flash(removed == 1 ? "Deleted" : "Deleted \(removed) items")
        }
    }

    /// Deletes the multi-selection, or the item under the cursor, keeping the cursor position.
    func deleteSelected() {
        var ids = Array(selection)
        if ids.isEmpty, let item = currentItem { ids = [item.id] }
        guard !ids.isEmpty else { return }
        delete(ids: ids)
        if let item = currentItem {
            selection = [item.id]
            anchor = item.id
        } else {
            selection = []
            anchor = nil
        }
    }

    func clear(keepPinned: Bool) {
        db.clear(keepPinned: keepPinned)
        selection = []
        anchor = nil
        cursor = 0
        reload()
        cleanupOrphans()
        flash(keepPinned ? "History cleared (pinned kept)" : "History cleared")
    }

    /// Called when the main window is shown.
    func resetForPresentation() {
        filter = .all
        query = ""
        selection = []
        anchor = nil
        cursor = 0
        reload()
        if let first = items.first {
            selection = [first.id]
            anchor = first.id
        }
        focusTick += 1
    }
}
