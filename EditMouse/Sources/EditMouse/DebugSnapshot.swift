#if DEBUG
import AppKit
import SwiftUI

/// Developer aid: `EDITMOUSE_SNAPSHOT=/some/dir .build/debug/EditMouse` writes a PNG of
/// each settings pane and quits. Not compiled into release builds.
enum DebugSnapshot {
    static func runIfRequested(state: AppState) {
        guard let dir = ProcessInfo.processInfo.environment["EDITMOUSE_SNAPSHOT"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            var items: [(String, SidebarItem)] = [("general", .general), ("live", .liveTest)]
            for (i, p) in state.config.profiles.prefix(2).enumerated() { items.append(("profile\(i)", .profile(p.id))) }
            for (name, item) in items {
                let root = SettingsRoot(initialSelection: item).environmentObject(state)
                    .frame(width: 900, height: 600)
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                                      styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
                let host = NSHostingView(rootView: root)
                window.contentView = host
                window.orderFrontRegardless()
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(1.0))
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
                }
                window.orderOut(nil)
            }
            exit(0)
        }
    }
}
#endif

#if DEBUG
import AppKit
enum DebugDump {
    static func run() {
        let env = ProcessInfo.processInfo.environment
        guard env["EDITMOUSE_DUMP"] != nil else { return }
        if let index = env["EDITMOUSE_SCREEN"].flatMap(Int.init) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let screen = NSScreen.screens[index]
                for w in NSApp.windows where w.title == "EditMouse" {
                    w.setFrameOrigin(NSPoint(x: screen.frame.minX + 40, y: screen.frame.minY + 40))
                    print("MOVED to", screen.localizedName)
                }
            }
        }
        if env["EDITMOUSE_HOLD"] != nil { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            for w in NSApp.windows where w.isVisible {
                print("WINDOW", w.title, w.frame, "occluded:", !w.occlusionState.contains(.visible), "screen:", w.screen?.localizedName ?? "nil")
                func walk(_ v: NSView, _ d: Int) {
                    guard d < 14 else { return }
                    let layerInfo = v.layer.map { "op=\($0.opacity) hidden=\($0.isHidden)" } ?? "nolayer"
                    print(String(repeating: "  ", count: d) + "\(type(of: v)) \(v.frame) hidden=\(v.isHidden) alpha=\(v.alphaValue) \(layerInfo)")
                    for s in v.subviews { walk(s, d + 1) }
                }
                if let root = w.contentView?.superview { walk(root, 0) }
            }
            exit(0)
        }
    }
}
#endif
