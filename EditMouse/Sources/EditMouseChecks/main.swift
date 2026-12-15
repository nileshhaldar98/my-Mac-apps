import Foundation
import EditMouseCore

private func mapping(_ kind: TriggerKind, _ mods: Modifiers = [], _ action: Action, enabled: Bool = true) -> Mapping {
    Mapping(enabled: enabled, trigger: Trigger(kind, modifiers: mods), action: action)
}

private func config(global: [Mapping], apps: [Profile] = []) -> AppConfig {
    AppConfig(profiles: [Profile(name: "Global", bundleID: nil, mappings: global)] + apps)
}

enum MatcherTests {
    static func appProfileOverridesGlobal() {
        let cfg = config(
            global: [mapping(.button(number: 4, click: .single), [], .builtin(.copy))],
            apps: [Profile(name: "Premiere", bundleID: "com.adobe.PremierePro",
                           mappings: [mapping(.button(number: 4, click: .single), [], .builtin(.undo))])]
        )
        let trigger = Trigger(.button(number: 4, click: .single))
        expect(Matcher(config: cfg, bundleID: "com.adobe.PremierePro.25").mapping(for: trigger)?.action == .builtin(.undo))
        expect(Matcher(config: cfg, bundleID: "com.apple.Safari").mapping(for: trigger)?.action == .builtin(.copy))
    }

    static func unmappedTriggerFallsBackToGlobal() {
        let cfg = config(
            global: [mapping(.button(number: 5, click: .single), [], .builtin(.paste))],
            apps: [Profile(name: "App", bundleID: "com.example.app",
                           mappings: [mapping(.button(number: 4, click: .single), [], .builtin(.undo))])]
        )
        let m = Matcher(config: cfg, bundleID: "com.example.app")
        expect(m.mapping(for: Trigger(.button(number: 5, click: .single)))?.action == .builtin(.paste))
    }

    static func disabledThingsAreIgnored() {
        var cfg = config(
            global: [mapping(.button(number: 4, click: .single), [], .builtin(.copy), enabled: false)],
            apps: [Profile(name: "App", bundleID: "com.example.app", enabled: false,
                           mappings: [mapping(.button(number: 5, click: .single), [], .builtin(.undo))])]
        )
        let m = Matcher(config: cfg, bundleID: "com.example.app")
        expect(m.mapping(for: Trigger(.button(number: 4, click: .single))) == nil)
        expect(m.mapping(for: Trigger(.button(number: 5, click: .single))) == nil)

        cfg.profiles[0].mappings[0].enabled = true
        cfg.enabled = false
        expect(Matcher(config: cfg, bundleID: nil).mapping(for: Trigger(.button(number: 4, click: .single))) == nil)
    }

    static func modifiersMustMatchExactly() {
        let cfg = config(global: [mapping(.button(number: 4, click: .single), .shift, .builtin(.redo))])
        let m = Matcher(config: cfg, bundleID: nil)
        expect(m.mapping(for: Trigger(.button(number: 4, click: .single), modifiers: .shift)) != nil)
        expect(m.mapping(for: Trigger(.button(number: 4, click: .single))) == nil)
        expect(m.mapping(for: Trigger(.button(number: 4, click: .single), modifiers: [.shift, .command])) == nil)
    }

    static func interestCoversEveryTriggerKind() {
        let cfg = config(global: [
            mapping(.button(number: 4, click: .long), [], .builtin(.undo)),
            mapping(.gesture(button: 4, direction: .left), [], .builtin(.undo)),
            mapping(.scroll(direction: .up, holdingButton: 5), [], .builtin(.undo)),
        ])
        let m = Matcher(config: cfg, bundleID: nil)
        let four = m.interest(button: 4, modifiers: [])
        expect(four.long && four.gesture && !four.single && !four.double && !four.scrollWhileHeld)
        expect(m.interest(button: 5, modifiers: []).scrollWhileHeld)
        expect(!m.interest(button: 6, modifiers: []).any)
        expect(!m.interest(button: 4, modifiers: .command).any)
    }

    static func gestureAndScrollDirections() {
        expect(Matcher.gestureDirection(dx: 10, dy: 5, threshold: 60) == nil)
        expect(Matcher.gestureDirection(dx: -80, dy: 10, threshold: 60) == .left)
        expect(Matcher.gestureDirection(dx: 5, dy: -70, threshold: 60) == .up)
        expect(Matcher.gestureDirection(dx: 0, dy: 90, threshold: 60) == .down)
        expect(Matcher.scrollDirection(vertical: 1, horizontal: 0) == .up)
        expect(Matcher.scrollDirection(vertical: -2, horizontal: 0.5) == .down)
        expect(Matcher.scrollDirection(vertical: 0, horizontal: -1) == .right)
        expect(Matcher.scrollDirection(vertical: 0, horizontal: 0) == nil)
    }
}

enum CodecTests {
    static func presetsRoundTrip() throws {
        let original = Presets.defaultConfig()
        let decoded = try ConfigCodec.decode(ConfigCodec.encode(original))
        expect(decoded == original)
        expect(decoded.profiles.count == 5)
        expect(decoded.profiles.first?.isGlobal == true)
    }

    static func everyActionKindRoundTrips() throws {
        let actions: [Action] = [
            .shortcut(Shortcut(Key.k, [.command, .shift])),
            .sequence([SequenceStep(shortcut: Shortcut(Key.c, .command), delayMs: 100)]),
            .text("hello"), .open("~/Movies"), .shell("echo hi"), .appleScript("beep"),
            .builtin(.volumeUp), .passThrough,
        ]
        let cfg = config(global: actions.map { mapping(.button(number: 6, click: .double), .option, $0) })
        expect(try ConfigCodec.decode(ConfigCodec.encode(cfg)) == cfg)
    }

    static func oldFileWithMissingFieldsLoadsWithDefaults() throws {
        let json = #"{"profiles":[{"id":"6E8C5A0E-1111-4C4B-9D0A-000000000001","name":"Global","enabled":true,"mappings":[]}]}"#
        let cfg = try ConfigCodec.decode(Data(json.utf8))
        expect(cfg.longPressMs == AppConfig().longPressMs)
        expect(cfg.enabled)
        expect(cfg.schemaVersion == ConfigCodec.currentVersion)
    }

    static func newerSchemaIsRejected() {
        let json = #"{"schemaVersion":99,"profiles":[]}"#
        expectThrows { try ConfigCodec.decode(Data(json.utf8)) }
    }

    static func normalizeGuaranteesOneGlobalFirst() throws {
        let json = #"{"profiles":[{"id":"6E8C5A0E-1111-4C4B-9D0A-000000000002","name":"App","bundleID":"com.x","enabled":true,"mappings":[]}]}"#
        let cfg = try ConfigCodec.decode(Data(json.utf8))
        expect(cfg.profiles.count == 2)
        expect(cfg.profiles[0].isGlobal)
    }
}

var failures = 0
var current = ""

func expect(_ condition: @autoclosure () throws -> Bool, line: Int = #line) {
    do {
        if try !condition() { failures += 1; print("  ✗ \(current) line \(line)") }
    } catch {
        failures += 1; print("  ✗ \(current) line \(line) threw \(error)")
    }
}

func expectThrows(line: Int = #line, _ body: () throws -> Any) {
    do { _ = try body(); failures += 1; print("  ✗ \(current) line \(line): expected an error") } catch {}
}

func check(_ name: String, _ body: () throws -> Void) {
    current = name
    do { try body(); } catch { failures += 1; print("  ✗ \(name) threw \(error)") }
}

enum CatalogTests {
    static func catalogIsClean() {
        for app in EditorCommands.apps {
            expect(app.commands.count >= 20)
            // No duplicate names inside an app, and every key has a readable name.
            expect(Set(app.commands.map(\.id)).count == app.commands.count)
            for command in app.commands { expect(!KeyCodes.name(for: command.shortcut.keyCode).hasPrefix("Key ")) }
        }
        expect(EditorCommands.app(forBundleID: "com.adobe.PremierePro.25")?.name == "Premiere Pro")
        expect(EditorCommands.app(forBundleID: "com.apple.Safari") == nil)
        let cut = EditorCommands.premiere.commands.first { $0.name.hasPrefix("Add Edit (") }
        expect(cut?.shortcut == Shortcut(Key.k, .command))
    }
}

check("appProfileOverridesGlobal", MatcherTests.appProfileOverridesGlobal)
check("unmappedTriggerFallsBackToGlobal", MatcherTests.unmappedTriggerFallsBackToGlobal)
check("disabledThingsAreIgnored", MatcherTests.disabledThingsAreIgnored)
check("modifiersMustMatchExactly", MatcherTests.modifiersMustMatchExactly)
check("interestCoversEveryTriggerKind", MatcherTests.interestCoversEveryTriggerKind)
check("gestureAndScrollDirections", MatcherTests.gestureAndScrollDirections)
check("presetsRoundTrip", CodecTests.presetsRoundTrip)
check("everyActionKindRoundTrips", CodecTests.everyActionKindRoundTrips)
check("oldFileWithMissingFieldsLoadsWithDefaults", CodecTests.oldFileWithMissingFieldsLoadsWithDefaults)
check("newerSchemaIsRejected", CodecTests.newerSchemaIsRejected)
check("normalizeGuaranteesOneGlobalFirst", CodecTests.normalizeGuaranteesOneGlobalFirst)
check("editorCommandCatalogIsClean", CatalogTests.catalogIsClean)
print(failures == 0 ? "All 12 checks passed" : "\(failures) check(s) failed")
exit(failures == 0 ? 0 : 1)
