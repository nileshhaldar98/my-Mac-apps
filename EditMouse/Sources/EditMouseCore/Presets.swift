import Foundation

/// Starter profiles. Every shortcut below assumes the app's DEFAULT keyboard
/// shortcuts; if you've remapped keys in the app, edit the mapping in EditMouse.
public enum Presets {
    public static func defaultConfig() -> AppConfig {
        AppConfig(profiles: [
            Profile(name: "Global", bundleID: nil),
            premiere(), afterEffects(), resolve(), finalCut(),
        ])
    }

    public static func allAppPresets() -> [Profile] {
        [premiere(), afterEffects(), resolve(), finalCut()]
    }

    private static func m(_ name: String, _ kind: TriggerKind, _ action: Action) -> Mapping {
        Mapping(name: name, trigger: Trigger(kind), action: action)
    }

    private static func key(_ code: UInt16, _ mods: Modifiers = []) -> Action {
        .shortcut(Shortcut(code, mods))
    }

    /// Shared layout so muscle memory carries across apps.
    private static func editorProfile(
        name: String, bundleID: String,
        cut: Action, cutName: String,
        zoomIn: Action, zoomOut: Action,
        previous: Action, next: Action, prevNextName: String
    ) -> Profile {
        Profile(name: name, bundleID: bundleID, mappings: [
            m("Undo", .button(number: 4, click: .single), .builtin(.undo)),
            m("Redo", .button(number: 5, click: .single), .builtin(.redo)),
            m(cutName, .button(number: 4, click: .long), cut),
            m("Play / Pause", .button(number: 3, click: .single), .builtin(.playPause)),
            m("Zoom timeline in", .scroll(direction: .up, holdingButton: 5), zoomIn),
            m("Zoom timeline out", .scroll(direction: .down, holdingButton: 5), zoomOut),
            m("Previous \(prevNextName)", .gesture(button: 3, direction: .left), previous),
            m("Next \(prevNextName)", .gesture(button: 3, direction: .right), next),
        ])
    }

    // Premiere Pro defaults: Add Edit ⌘K, zoom = / -, edit points ↑ / ↓.
    public static func premiere() -> Profile {
        editorProfile(
            name: "Premiere Pro", bundleID: "com.adobe.PremierePro",
            cut: key(Key.k, .command), cutName: "Add Edit (cut at playhead)",
            zoomIn: key(Key.equal), zoomOut: key(Key.minus),
            previous: key(Key.up), next: key(Key.down), prevNextName: "edit point"
        )
    }

    // After Effects defaults: Split Layer ⇧⌘D, zoom = / -, keyframes J / K.
    public static func afterEffects() -> Profile {
        editorProfile(
            name: "After Effects", bundleID: "com.adobe.AfterEffects",
            cut: key(Key.d, [.command, .shift]), cutName: "Split layer",
            zoomIn: key(Key.equal), zoomOut: key(Key.minus),
            previous: key(Key.j), next: key(Key.k), prevNextName: "keyframe"
        )
    }

    // DaVinci Resolve defaults: Split Clip ⌘\, zoom ⌘= / ⌘-, edit points ↑ / ↓.
    public static func resolve() -> Profile {
        editorProfile(
            name: "DaVinci Resolve", bundleID: "com.blackmagic-design.DaVinciResolve",
            cut: key(Key.backslash, .command), cutName: "Split clip",
            zoomIn: key(Key.equal, .command), zoomOut: key(Key.minus, .command),
            previous: key(Key.up), next: key(Key.down), prevNextName: "edit point"
        )
    }

    // Final Cut Pro defaults: Blade ⌘B, zoom ⌘= / ⌘-, edit points ↑ / ↓.
    public static func finalCut() -> Profile {
        editorProfile(
            name: "Final Cut Pro", bundleID: "com.apple.FinalCut",
            cut: key(Key.b, .command), cutName: "Blade at playhead",
            zoomIn: key(Key.equal, .command), zoomOut: key(Key.minus, .command),
            previous: key(Key.up), next: key(Key.down), prevNextName: "edit point"
        )
    }
}
