import Foundation
import AppKit

/// Polls NSPasteboard.general.changeCount (macOS has no clipboard-change notification).
/// Contents are read ONLY when the change count differs from the last seen value.
final class ClipboardMonitor {
    static let shared = ClipboardMonitor()

    /// Called on the main thread for every accepted capture.
    var onCapture: ((Capture) -> Void)?

    /// Set to the pasteboard's changeCount after CLIPSTACK writes to it, so our own writes are skipped.
    var ignoreCount: Int = -1

    private var timer: Timer?
    private var lastCount: Int

    static let maxTextBytes = 2_000_000
    static let maxRTFBytes = 512 * 1024
    static let maxImageBytes = 30 * 1024 * 1024

    /// Marker types used by password managers and other apps (see nspasteboard.org).
    private static let skipTypes: Set<String> = [
        "org.nspasteboard.ConcealedType",
        "org.nspasteboard.TransientType",
        "com.agilebits.onepassword",
        "de.petermaurer.TransientPasteboardType"
    ]

    private init() {
        lastCount = NSPasteboard.general.changeCount
    }

    var isRunning: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        lastCount = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in
            self?.tick()
        }
        t.tolerance = 0.15
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let pasteboard = NSPasteboard.general
        let count = pasteboard.changeCount
        guard count != lastCount else { return }
        // Always advance, even while paused, so copies made while paused are never captured later.
        lastCount = count
        if AppSettings.shared.paused { return }
        if count == ignoreCount { return }
        guard let capture = read(pasteboard) else { return }
        onCapture?(capture)
    }

    private func read(_ pasteboard: NSPasteboard) -> Capture? {
        let settings = AppSettings.shared
        let types = pasteboard.types ?? []
        if types.isEmpty { return nil }
        let typeNames = Set(types.map { $0.rawValue })

        // Respect concealed / transient markers.
        if !typeNames.isDisjoint(with: ClipboardMonitor.skipTypes) { return nil }

        // Copied on an iPhone / iPad and delivered by Universal Clipboard (Handoff).
        let isRemote = typeNames.contains(UniversalClipboard.remoteType)

        let appName: String?
        let bundleID: String?
        if isRemote {
            guard settings.monitorUniversal else { return nil }
            appName = UniversalClipboard.sourceName
            bundleID = UniversalClipboard.bundleID
        } else {
            // Source app (best effort: the frontmost app at the time we notice the change).
            let front = NSWorkspace.shared.frontmostApplication
            if let front = front, front.processIdentifier == ProcessInfo.processInfo.processIdentifier { return nil }
            if let id = front?.bundleIdentifier, id == Bundle.main.bundleIdentifier { return nil }
            if settings.isExcluded(front?.bundleIdentifier) { return nil }
            appName = front?.localizedName
            bundleID = front?.bundleIdentifier
        }

        // 1. Files copied in Finder (or elsewhere).
        if typeNames.contains(NSPasteboard.PasteboardType.fileURL.rawValue) {
            guard settings.monitorFiles else { return nil }
            let objects = pasteboard.readObjects(forClasses: [NSURL.self],
                                                 options: [.urlReadingFileURLsOnly: true]) ?? []
            let urls = objects.compactMap { $0 as? URL }
            if !urls.isEmpty {
                let paths = urls.map { $0.path }
                return Capture(kind: .file, text: paths.joined(separator: "\n"), rtf: nil,
                               imageData: nil, imageType: nil, paths: paths,
                               app: appName, bundle: bundleID)
            }
        }

        // 2. Text (plain, with RTF attached when available).
        if let string = pasteboard.string(forType: .string),
           !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if string.utf8.count > ClipboardMonitor.maxTextBytes { return nil }
            if settings.sensitiveFilter && SensitiveFilter.isSensitive(string) { return nil }
            var rtf: Data? = nil
            if typeNames.contains(NSPasteboard.PasteboardType.rtf.rawValue),
               let data = pasteboard.data(forType: .rtf),
               data.count <= ClipboardMonitor.maxRTFBytes {
                rtf = data
            }
            let kind: ClipKind = LinkClassifier.isLink(string) ? .link : .text
            return Capture(kind: kind, text: string, rtf: rtf, imageData: nil, imageType: nil,
                           paths: [], app: appName, bundle: bundleID)
        }

        // 3. Images.
        guard settings.monitorImages else { return nil }
        let candidates: [(NSPasteboard.PasteboardType, String)] = [
            (.png, "png"),
            (NSPasteboard.PasteboardType("public.jpeg"), "jpeg"),
            (.tiff, "tiff")
        ]
        for (type, ext) in candidates where typeNames.contains(type.rawValue) {
            if let data = pasteboard.data(forType: type), !data.isEmpty,
               data.count <= ClipboardMonitor.maxImageBytes {
                return Capture(kind: .image, text: nil, rtf: nil, imageData: data, imageType: ext,
                               paths: [], app: appName, bundle: bundleID)
            }
        }
        return nil
    }
}

// MARK: - Link classification

enum LinkClassifier {
    /// A single token that is a URL with a scheme, starts with "www.", or is an email address.
    static func isLink(_ string: String) -> Bool {
        let t = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 4096 else { return false }
        if t.contains(where: { $0.isWhitespace }) { return false }
        if t.lowercased().hasPrefix("www."), t.count > 5 { return true }
        if t.range(of: "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$", options: .regularExpression) != nil {
            return true
        }
        if t.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://[^\\s]+$", options: .regularExpression) != nil {
            return true
        }
        if t.range(of: "^(mailto|tel|sms|facetime):[^\\s]+$", options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        return false
    }
}

// MARK: - Sensitive content filter

enum SensitiveFilter {
    private static let regexes: [NSRegularExpression] = [
        "-----BEGIN [A-Z0-9 ]*PRIVATE KEY( BLOCK)?-----",       // PEM / OpenSSH / PGP private keys
        "\\b(AKIA|ASIA)[0-9A-Z]{16}\\b",                         // AWS access key IDs
        "\\bgh[pousr]_[A-Za-z0-9]{36,}\\b",                      // GitHub tokens
        "\\bgithub_pat_[A-Za-z0-9_]{22,}\\b",                    // GitHub fine-grained tokens
        "\\bsk-[A-Za-z0-9_-]{20,}",                              // OpenAI / Anthropic / Stripe style secret keys
        "\\bxox[abposr]-[A-Za-z0-9-]{10,}",                      // Slack tokens
        "\\beyJ[A-Za-z0-9_-]{8,}\\.eyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}" // JWTs
    ].compactMap { try? NSRegularExpression(pattern: $0, options: []) }

    private static let cardCandidate: NSRegularExpression? =
        try? NSRegularExpression(pattern: "(?<![0-9])[3-6][0-9]{3}(?:[ -]?[0-9]){9,15}(?![0-9])", options: [])

    static func isSensitive(_ text: String) -> Bool {
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        for regex in regexes where regex.firstMatch(in: text, options: [], range: range) != nil {
            return true
        }
        if let card = cardCandidate {
            for match in card.matches(in: text, options: [], range: range) {
                let digits = ns.substring(with: match.range).filter { $0.isASCII && $0.isNumber }
                if (13...19).contains(digits.count) && luhn(digits) { return true }
            }
        }
        return false
    }

    static func luhn(_ digits: String) -> Bool {
        var sum = 0
        var double = false
        for ch in digits.reversed() {
            guard let d = ch.wholeNumberValue else { return false }
            var v = d
            if double {
                v *= 2
                if v > 9 { v -= 9 }
            }
            sum += v
            double.toggle()
        }
        return sum % 10 == 0
    }
}
