import Foundation
import CryptoKit

// MARK: - Kind

enum ClipKind: Int, CaseIterable {
    case text = 0
    case link = 1
    case image = 2
    case file = 3

    var label: String {
        switch self {
        case .text: return "Text"
        case .link: return "Link"
        case .image: return "Image"
        case .file: return "File"
        }
    }

    var symbol: String {
        switch self {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .image: return "photo"
        case .file: return "doc"
        }
    }
}

// MARK: - Item (a row loaded from the database)

struct ClipItem: Identifiable, Hashable {
    let id: Int64
    let kind: ClipKind
    /// First ~1500 characters of the stored text (full text is loaded on demand).
    let preview: String
    let app: String?
    let bundle: String?
    let created: Date
    var pinned: Bool
    /// File name inside ClipStack/images (image items only).
    let imageFile: String?
    /// File system paths (file items only).
    let paths: [String]
    /// "png" / "jpeg" (image items only).
    let imageType: String?
    let hasRTF: Bool
}

// MARK: - Capture (something read from the pasteboard, not yet stored)

struct Capture {
    var kind: ClipKind
    var text: String?
    var rtf: Data?
    var imageData: Data?
    /// "png", "jpeg" or "tiff"
    var imageType: String?
    var paths: [String] = []
    var app: String?
    var bundle: String?
}

// MARK: - Sidebar filters

enum SidebarFilter: String, CaseIterable, Identifiable {
    case all
    case pinned
    case text
    case links
    case images
    case files
    case recent
    case iphone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All History"
        case .pinned: return "Pinned"
        case .text: return "Text"
        case .links: return "Links"
        case .images: return "Images"
        case .files: return "Files"
        case .recent: return "Recently Copied"
        case .iphone: return "From iPhone"
        }
    }

    var symbol: String {
        switch self {
        case .all: return "tray.full"
        case .pinned: return "pin"
        case .text: return "text.alignleft"
        case .links: return "link"
        case .images: return "photo"
        case .files: return "doc"
        case .recent: return "clock"
        case .iphone: return "iphone"
        }
    }

    /// Filters shown in the main group of the sidebar ("Recently Copied" is shown separately).
    static var mainGroup: [SidebarFilter] { [.all, .pinned, .text, .links, .images, .files] }
}

// MARK: - Universal Clipboard (copies made on iPhone / iPad)

enum UniversalClipboard {
    /// Pasteboard type macOS adds when the content came from another Apple device via Handoff.
    static let remoteType = "com.apple.is-remote-clipboard"
    /// Stored in the `bundle` column so these items can be filtered.
    static let bundleID = "com.apple.universal-clipboard"
    static let sourceName = "iPhone / iPad"
}

// MARK: - Hashing

enum Hash {
    static func sha256(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(_ string: String) -> String {
        sha256(Data(string.utf8))
    }
}
