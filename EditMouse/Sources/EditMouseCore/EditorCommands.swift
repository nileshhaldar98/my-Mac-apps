import Foundation

/// A named editing command with the app's DEFAULT macOS shortcut.
/// If you've changed a shortcut inside the app, record your own instead.
public struct EditorCommand: Hashable, Sendable, Identifiable {
    public let name: String
    public let category: String
    public let shortcut: Shortcut
    public var id: String { category + "/" + name }

    public init(_ category: String, _ name: String, _ key: UInt16, _ mods: Modifiers = []) {
        self.category = category
        self.name = name
        shortcut = Shortcut(key, mods)
    }
}

public struct EditorApp: Hashable, Sendable, Identifiable {
    public let name: String
    /// Matched as a prefix, like profile bundle IDs.
    public let bundleID: String
    public let commands: [EditorCommand]
    public var id: String { bundleID }

    /// Categories in the order they first appear.
    public var categories: [String] {
        var seen: [String] = []
        for command in commands where !seen.contains(command.category) { seen.append(command.category) }
        return seen
    }
}

public enum EditorCommands {
    public static let apps: [EditorApp] = [premiere, afterEffects, resolve, finalCut]

    /// The app whose bundle ID the given one starts with, if any.
    public static func app(forBundleID bundleID: String?) -> EditorApp? {
        guard let bundleID else { return nil }
        return apps.first { bundleID.hasPrefix($0.bundleID) || $0.bundleID.hasPrefix(bundleID) }
    }

    /// The command in this app whose shortcut and name match a mapping, for showing it again.
    public static func command(in app: EditorApp, shortcut: Shortcut, name: String) -> EditorCommand? {
        app.commands.first { $0.shortcut == shortcut && $0.name == name }
            ?? app.commands.first { $0.shortcut == shortcut }
    }

    // Key codes for punctuation and keys the presets don't name.
    private static let bracketL: UInt16 = 33, bracketR: UInt16 = 30, semicolon: UInt16 = 41
    private static let quote: UInt16 = 39, comma: UInt16 = 43, period: UInt16 = 47, slash: UInt16 = 44
    private static let grave: UInt16 = 50, home: UInt16 = 115, end: UInt16 = 119, f9: UInt16 = 101
    private static let n1: UInt16 = 18, n2: UInt16 = 19, n3: UInt16 = 20, n4: UInt16 = 21
    private static let n5: UInt16 = 23, n6: UInt16 = 22, n7: UInt16 = 26

    // MARK: Premiere Pro (macOS default keyboard shortcuts)

    public static let premiere = EditorApp(name: "Premiere Pro", bundleID: "com.adobe.PremierePro", commands: [
        // Editing
        EditorCommand("Editing", "Add Edit (cut at playhead)", Key.k, .command),
        EditorCommand("Editing", "Add Edit to All Tracks", Key.k, [.command, .shift]),
        EditorCommand("Editing", "Ripple Delete", Key.delete, .option),
        EditorCommand("Editing", "Clear (delete)", Key.delete),
        EditorCommand("Editing", "Ripple Trim Previous Edit to Playhead", Key.q),
        EditorCommand("Editing", "Ripple Trim Next Edit to Playhead", Key.w),
        EditorCommand("Editing", "Trim Previous Edit to Playhead", Key.q, .option),
        EditorCommand("Editing", "Trim Next Edit to Playhead", Key.w, .option),
        EditorCommand("Editing", "Extend Selected Edit to Playhead", Key.e),
        EditorCommand("Editing", "Insert", comma),
        EditorCommand("Editing", "Overwrite", period),
        EditorCommand("Editing", "Lift", semicolon),
        EditorCommand("Editing", "Extract", quote),
        EditorCommand("Editing", "Match Frame", Key.f),
        EditorCommand("Editing", "Reverse Match Frame", Key.r, .shift),
        EditorCommand("Editing", "Speed / Duration…", Key.r, .command),
        EditorCommand("Editing", "Link / Unlink", Key.l, .command),
        EditorCommand("Editing", "Group", Key.g, .command),
        EditorCommand("Editing", "Ungroup", Key.g, [.command, .shift]),
        EditorCommand("Editing", "Enable / Disable Clip", Key.e, [.command, .shift]),
        EditorCommand("Editing", "Toggle Snapping", Key.s),
        EditorCommand("Editing", "Apply Video Transition", Key.d, .command),
        EditorCommand("Editing", "Apply Audio Transition", Key.d, [.command, .shift]),
        EditorCommand("Editing", "Apply Default Transitions to Selection", Key.d, .shift),
        EditorCommand("Editing", "Duplicate", Key.c, [.command, .shift]),
        EditorCommand("Editing", "Paste Insert", Key.v, [.command, .shift]),
        EditorCommand("Editing", "Paste Attributes", Key.v, [.command, .option]),
        // Tools
        EditorCommand("Tools", "Selection Tool", Key.v),
        EditorCommand("Tools", "Razor Tool", Key.c),
        EditorCommand("Tools", "Ripple Edit Tool", Key.b),
        EditorCommand("Tools", "Rolling Edit Tool", Key.n),
        EditorCommand("Tools", "Rate Stretch Tool", Key.r),
        EditorCommand("Tools", "Track Select Forward Tool", Key.a),
        EditorCommand("Tools", "Track Select Backward Tool", Key.a, .shift),
        EditorCommand("Tools", "Slip Tool", Key.y),
        EditorCommand("Tools", "Slide Tool", Key.u),
        EditorCommand("Tools", "Pen Tool", Key.p),
        EditorCommand("Tools", "Hand Tool", Key.h),
        EditorCommand("Tools", "Zoom Tool", Key.z),
        EditorCommand("Tools", "Type Tool", Key.t),
        // Playback & navigation
        EditorCommand("Playback", "Play / Stop", Key.space),
        EditorCommand("Playback", "Shuttle Left", Key.j),
        EditorCommand("Playback", "Shuttle Stop", Key.k),
        EditorCommand("Playback", "Shuttle Right", Key.l),
        EditorCommand("Playback", "Step Back 1 Frame", Key.left),
        EditorCommand("Playback", "Step Forward 1 Frame", Key.right),
        EditorCommand("Playback", "Step Back 5 Frames", Key.left, .shift),
        EditorCommand("Playback", "Step Forward 5 Frames", Key.right, .shift),
        EditorCommand("Playback", "Go to Previous Edit Point", Key.up),
        EditorCommand("Playback", "Go to Next Edit Point", Key.down),
        EditorCommand("Playback", "Go to In", Key.i, .shift),
        EditorCommand("Playback", "Go to Out", Key.o, .shift),
        EditorCommand("Playback", "Go to Sequence Start", home),
        EditorCommand("Playback", "Go to Sequence End", end),
        // Marking
        EditorCommand("Marking", "Mark In", Key.i),
        EditorCommand("Marking", "Mark Out", Key.o),
        EditorCommand("Marking", "Mark Clip", Key.x),
        EditorCommand("Marking", "Mark Selection", slash),
        EditorCommand("Marking", "Clear In", Key.i, .option),
        EditorCommand("Marking", "Clear Out", Key.o, .option),
        EditorCommand("Marking", "Clear In and Out", Key.x, .option),
        EditorCommand("Marking", "Add Marker", Key.m),
        EditorCommand("Marking", "Go to Next Marker", Key.m, .shift),
        EditorCommand("Marking", "Go to Previous Marker", Key.m, [.command, .shift]),
        EditorCommand("Marking", "Select Clip at Playhead", Key.d),
        EditorCommand("Marking", "Deselect All", Key.a, [.command, .shift]),
        // Audio
        EditorCommand("Audio", "Audio Gain…", Key.g),
        EditorCommand("Audio", "Increase Clip Volume", bracketR),
        EditorCommand("Audio", "Decrease Clip Volume", bracketL),
        EditorCommand("Audio", "Increase Clip Volume Many", bracketR, .shift),
        EditorCommand("Audio", "Decrease Clip Volume Many", bracketL, .shift),
        // View
        EditorCommand("View", "Zoom In (timeline)", Key.equal),
        EditorCommand("View", "Zoom Out (timeline)", Key.minus),
        EditorCommand("View", "Zoom to Sequence", Key.backslash),
        EditorCommand("View", "Maximize Panel", grave),
        EditorCommand("View", "Render Effects In to Out", Key.returnKey),
        EditorCommand("View", "Project Panel", n1, .shift),
        EditorCommand("View", "Source Monitor", n2, .shift),
        EditorCommand("View", "Timeline", n3, .shift),
        EditorCommand("View", "Program Monitor", n4, .shift),
        EditorCommand("View", "Effect Controls", n5, .shift),
        EditorCommand("View", "Audio Track Mixer", n6, .shift),
        EditorCommand("View", "Effects Panel", n7, .shift),
        // File
        EditorCommand("File", "Save", Key.s, .command),
        EditorCommand("File", "Import…", Key.i, .command),
        EditorCommand("File", "Export Media…", Key.m, .command),
        EditorCommand("File", "Undo", Key.z, .command),
        EditorCommand("File", "Redo", Key.z, [.command, .shift]),
    ])

    // MARK: After Effects

    public static let afterEffects = EditorApp(name: "After Effects", bundleID: "com.adobe.AfterEffects", commands: [
        EditorCommand("Layers", "Split Layer", Key.d, [.command, .shift]),
        EditorCommand("Layers", "Duplicate", Key.d, .command),
        EditorCommand("Layers", "Pre-compose…", Key.c, [.command, .shift]),
        EditorCommand("Layers", "Trim Layer In to Time", bracketL, .option),
        EditorCommand("Layers", "Trim Layer Out to Time", bracketR, .option),
        EditorCommand("Layers", "Move Layer In to Time", bracketL),
        EditorCommand("Layers", "Move Layer Out to Time", bracketR),
        EditorCommand("Layers", "New Solid…", Key.y, .command),
        EditorCommand("Layers", "New Adjustment Layer", Key.y, [.command, .option]),
        EditorCommand("Layers", "New Null Object", Key.y, [.command, .option, .shift]),
        EditorCommand("Properties", "Position", Key.p),
        EditorCommand("Properties", "Scale", Key.s),
        EditorCommand("Properties", "Rotation", Key.r),
        EditorCommand("Properties", "Opacity", Key.t),
        EditorCommand("Properties", "Anchor Point", Key.a),
        EditorCommand("Keyframes", "Previous Keyframe", Key.j),
        EditorCommand("Keyframes", "Next Keyframe", Key.k),
        EditorCommand("Keyframes", "Easy Ease", f9),
        EditorCommand("Keyframes", "Toggle Hold Keyframe", Key.h, [.command, .option]),
        EditorCommand("Timeline", "Preview (Play / Stop)", Key.space),
        EditorCommand("Timeline", "Set Work Area Start", Key.b),
        EditorCommand("Timeline", "Set Work Area End", Key.n),
        EditorCommand("Timeline", "Zoom In (time)", Key.equal),
        EditorCommand("Timeline", "Zoom Out (time)", Key.minus),
        EditorCommand("Timeline", "Previous Frame", Key.left, .command),
        EditorCommand("Timeline", "Next Frame", Key.right, .command),
        EditorCommand("File", "Save", Key.s, .command),
        EditorCommand("File", "Undo", Key.z, .command),
        EditorCommand("File", "Redo", Key.z, [.command, .shift]),
    ])

    // MARK: DaVinci Resolve

    public static let resolve = EditorApp(name: "DaVinci Resolve", bundleID: "com.blackmagic-design.DaVinciResolve", commands: [
        EditorCommand("Editing", "Split Clip", Key.backslash, .command),
        EditorCommand("Editing", "Ripple Delete", Key.delete, .shift),
        EditorCommand("Editing", "Delete", Key.delete),
        EditorCommand("Editing", "Toggle Snapping", Key.n),
        EditorCommand("Editing", "Linked Selection", Key.l, [.command, .shift]),
        EditorCommand("Editing", "Insert Clip", f9),
        EditorCommand("Tools", "Selection Mode", Key.a),
        EditorCommand("Tools", "Trim Edit Mode", Key.t),
        EditorCommand("Tools", "Blade Edit Mode", Key.b),
        EditorCommand("Playback", "Play / Stop", Key.space),
        EditorCommand("Playback", "Play Reverse", Key.j),
        EditorCommand("Playback", "Stop", Key.k),
        EditorCommand("Playback", "Play Forward", Key.l),
        EditorCommand("Playback", "Previous Edit", Key.up),
        EditorCommand("Playback", "Next Edit", Key.down),
        EditorCommand("Playback", "Previous Frame", Key.left),
        EditorCommand("Playback", "Next Frame", Key.right),
        EditorCommand("Marking", "Mark In", Key.i),
        EditorCommand("Marking", "Mark Out", Key.o),
        EditorCommand("Marking", "Add Marker", Key.m),
        EditorCommand("View", "Zoom In", Key.equal, .command),
        EditorCommand("View", "Zoom Out", Key.minus, .command),
        EditorCommand("File", "Save Project", Key.s, .command),
        EditorCommand("File", "Undo", Key.z, .command),
        EditorCommand("File", "Redo", Key.z, [.command, .shift]),
    ])

    // MARK: Final Cut Pro

    public static let finalCut = EditorApp(name: "Final Cut Pro", bundleID: "com.apple.FinalCut", commands: [
        EditorCommand("Editing", "Blade at Playhead", Key.b, .command),
        EditorCommand("Editing", "Connect to Primary Storyline", Key.q),
        EditorCommand("Editing", "Insert", Key.w),
        EditorCommand("Editing", "Append to Storyline", Key.e),
        EditorCommand("Editing", "Overwrite", Key.d),
        EditorCommand("Editing", "Delete", Key.delete),
        EditorCommand("Editing", "Trim Start", bracketL, .option),
        EditorCommand("Editing", "Trim End", bracketR, .option),
        EditorCommand("Editing", "Retime Editor", Key.r, .command),
        EditorCommand("Editing", "Detach Audio", Key.s, [.control, .shift]),
        EditorCommand("Editing", "Add Default Transition", Key.t, .command),
        EditorCommand("Editing", "Toggle Snapping", Key.n),
        EditorCommand("Editing", "Toggle Skimming", Key.s),
        EditorCommand("Tools", "Select Tool", Key.a),
        EditorCommand("Tools", "Blade Tool", Key.b),
        EditorCommand("Tools", "Range Selection Tool", Key.r),
        EditorCommand("Tools", "Position Tool", Key.p),
        EditorCommand("Playback", "Play / Pause", Key.space),
        EditorCommand("Playback", "Play Reverse", Key.j),
        EditorCommand("Playback", "Stop", Key.k),
        EditorCommand("Playback", "Play Forward", Key.l),
        EditorCommand("Playback", "Previous Edit", Key.up),
        EditorCommand("Playback", "Next Edit", Key.down),
        EditorCommand("Marking", "Set Range Start", Key.i),
        EditorCommand("Marking", "Set Range End", Key.o),
        EditorCommand("Marking", "Add Marker", Key.m),
        EditorCommand("View", "Zoom In", Key.equal, .command),
        EditorCommand("View", "Zoom Out", Key.minus, .command),
        EditorCommand("View", "Zoom to Fit", Key.z, .shift),
        EditorCommand("File", "Undo", Key.z, .command),
        EditorCommand("File", "Redo", Key.z, [.command, .shift]),
    ])
}
