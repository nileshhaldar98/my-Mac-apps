import Foundation

/// The iCloud Drive folder used by the free sync mode: `iCloud Drive/Battery Hub/`.
///
/// - macOS: the menu bar app is not sandboxed, so it uses the folder directly and creates it.
/// - iOS:   the user picks the same folder once in the Files picker; we keep a
///          security-scoped bookmark in the App Group so App Intents and background
///          refreshes can use it later without asking again.
public enum SharedFolder {
    public static let folderName = "Battery Hub"
    private static let bookmarkKey = "iCloudFolderBookmark"

    #if os(macOS)
    public static var macDefaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
    }
    #endif

    public static var isConfigured: Bool {
        #if os(macOS)
        return true
        #else
        return AppGroup.defaults.data(forKey: bookmarkKey) != nil
        #endif
    }

    /// Human-readable location for Settings screens.
    public static var displayPath: String {
        #if os(macOS)
        return "iCloud Drive › \(folderName)"
        #else
        guard let url = try? resolveBookmark() else { return "Not chosen" }
        return url.lastPathComponent
        #endif
    }

    /// Runs `body` with access to the folder, handling security scope on iOS.
    public static func withAccess<T>(_ body: (URL) throws -> T) throws -> T {
        #if os(macOS)
        let url = macDefaultURL
        let iCloudRoot = url.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: iCloudRoot.path) else {
            throw SyncError.folderUnavailable(iCloudRoot.path)
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return try body(url)
        #else
        let url = try resolveBookmark()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try body(url)
        #endif
    }

    #if os(iOS)
    /// Call with the URL returned by the folder picker.
    public static func saveBookmark(for url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        AppGroup.defaults.set(data, forKey: bookmarkKey)
    }

    public static func clearBookmark() {
        AppGroup.defaults.removeObject(forKey: bookmarkKey)
    }

    private static func resolveBookmark() throws -> URL {
        guard let data = AppGroup.defaults.data(forKey: bookmarkKey) else { throw SyncError.folderNotChosen }
        var stale = false
        let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        if stale { try? saveBookmark(for: url) }
        return url
    }
    #endif
}
