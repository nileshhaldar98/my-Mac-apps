import AppKit

// Entry point. CLIPSTACK is a menu-bar (accessory) app: no Dock icon, keeps running
// in the background so clipboard monitoring continues while its window is closed.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()   // strong reference kept for the lifetime of run()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
