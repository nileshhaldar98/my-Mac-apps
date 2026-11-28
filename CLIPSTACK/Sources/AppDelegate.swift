import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem?
    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var keyMonitor: Any?
    private var cancellables = Set<AnyCancellable>()

    private let store = Store.shared
    private let settings = AppSettings.shared

    private static let openHotKeyID: UInt32 = 1
    private static let pauseHotKeyID: UInt32 = 2
    private static let launchedBeforeKey = "hasLaunchedBefore"

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings.applyTheme()
        buildMainMenu()
        setupStatusItem()

        AppActions.hideWindow = { [weak self] in self?.hideMainWindow() }
        AppActions.openSettings = { [weak self] in self?.openSettings() }
        AppActions.clearHistory = { [weak self] in self?.confirmClearHistory() }
        AppActions.togglePause = { [weak self] in self?.togglePause() }
        AppActions.suspendHotKeys = { [weak self] suspend in
            if suspend {
                HotKeyCenter.shared.unregisterAll()
            } else {
                self?.registerHotKeys()
            }
        }

        // Start paused if the user turned off automatic monitoring.
        if !settings.startMonitoring {
            settings.paused = true
        }

        store.start()
        ClipboardMonitor.shared.onCapture = { [weak self] capture in
            self?.store.ingest(capture)
        }
        ClipboardMonitor.shared.start()

        registerHotKeys()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(shortcutsDidChange(_:)),
                                               name: AppSettings.shortcutsChanged,
                                               object: nil)

        // `$paused` publishes on willSet, so use the delivered value.
        settings.$paused
            .removeDuplicates()
            .sink { [weak self] paused in
                self?.updateStatusIcon(paused: paused)
            }
            .store(in: &cancellables)

        installKeyMonitor()
        settings.refreshLaunchStatus()

        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: AppDelegate.launchedBeforeKey) {
            defaults.set(true, forKey: AppDelegate.launchedBeforeKey)
            showMainWindow()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        ClipboardMonitor.shared.stop()
        HotKeyCenter.shared.unregisterAll()
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    // MARK: - Hidden main menu (makes ⌘C/⌘V/⌘A/⌘Z, ⌘, and ⌘Q work in an accessory app)

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu(title: "CLIPSTACK")
        let settingsItem = appMenu.addItem(withTitle: "Settings…", action: #selector(openSettingsAction(_:)), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit CLIPSTACK", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Status item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        item.button?.toolTip = "CLIPSTACK"
        statusItem = item
        updateStatusIcon(paused: settings.paused)
    }

    private func updateStatusIcon(paused: Bool) {
        let name = paused ? "pause.circle" : "doc.on.clipboard"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: paused ? "CLIPSTACK (paused)" : "CLIPSTACK")
        image?.isTemplate = true
        statusItem?.button?.image = image
        statusItem?.button?.toolTip = paused ? "CLIPSTACK — monitoring paused" : "CLIPSTACK — monitoring"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let count = store.totalStored
        let countText = count == 1 ? "1 item" : "\(count) items"
        let statusTitle = settings.paused ? "● Paused · \(countText)" : "● Monitoring · \(countText)"
        let status = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        status.isEnabled = false
        let color: NSColor = settings.paused ? .systemOrange : .systemGreen
        let attributed = NSMutableAttributedString(string: statusTitle, attributes: [
            .font: NSFont.menuFont(ofSize: 0),
            .foregroundColor: NSColor.secondaryLabelColor
        ])
        attributed.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: 1))
        status.attributedTitle = attributed
        menu.addItem(status)
        menu.addItem(NSMenuItem.separator())

        let open = NSMenuItem(title: "Open Clipboard History", action: #selector(openHistoryAction(_:)), keyEquivalent: "")
        open.target = self
        applyShortcut(settings.openShortcut, to: open)
        menu.addItem(open)

        let pause = NSMenuItem(title: settings.paused ? "Resume Monitoring" : "Pause Monitoring",
                               action: #selector(togglePauseAction(_:)), keyEquivalent: "")
        pause.target = self
        applyShortcut(settings.pauseShortcut, to: pause)
        menu.addItem(pause)

        menu.addItem(NSMenuItem.separator())

        let clear = NSMenuItem(title: "Clear History…", action: #selector(clearHistoryAction(_:)), keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)

        let prefs = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction(_:)), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)

        menu.addItem(NSMenuItem.separator())

        let quit = NSMenuItem(title: "Quit CLIPSTACK", action: #selector(quitAction(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    /// Shows the global shortcut next to a menu item (display only; the hotkey itself is global).
    private func applyShortcut(_ shortcut: Shortcut, to item: NSMenuItem) {
        guard let key = AppDelegate.menuKeyEquivalent(for: shortcut.keyCode) else { return }
        item.keyEquivalent = key
        var mask: NSEvent.ModifierFlags = []
        if shortcut.modifiers & Shortcut.carbonCommand != 0 { mask.insert(.command) }
        if shortcut.modifiers & Shortcut.carbonShift != 0 { mask.insert(.shift) }
        if shortcut.modifiers & Shortcut.carbonOption != 0 { mask.insert(.option) }
        if shortcut.modifiers & Shortcut.carbonControl != 0 { mask.insert(.control) }
        item.keyEquivalentModifierMask = mask
    }

    private static func menuKeyEquivalent(for keyCode: UInt32) -> String? {
        let name = Shortcut.keyName(keyCode)
        guard name.count == 1, let scalar = name.unicodeScalars.first, scalar.isASCII else { return nil }
        return name.lowercased()
    }

    // MARK: - Menu actions

    @objc private func openHistoryAction(_ sender: Any?) { showMainWindow() }
    @objc private func togglePauseAction(_ sender: Any?) { togglePause() }
    @objc private func clearHistoryAction(_ sender: Any?) { confirmClearHistory() }
    @objc private func openSettingsAction(_ sender: Any?) { openSettings() }
    @objc private func quitAction(_ sender: Any?) { NSApp.terminate(nil) }

    @objc private func shortcutsDidChange(_ notification: Notification) {
        registerHotKeys()
    }

    // MARK: - Hotkeys

    private func registerHotKeys() {
        var issues: [String] = []
        let open = settings.openShortcut
        let pause = settings.pauseShortcut
        let openOK = HotKeyCenter.shared.register(id: AppDelegate.openHotKeyID,
                                                  keyCode: open.keyCode,
                                                  modifiers: open.modifiers) { [weak self] in
            self?.toggleMainWindow()
        }
        if !openOK { issues.append("\(open.display) could not be registered (another app may be using it).") }
        let pauseOK = HotKeyCenter.shared.register(id: AppDelegate.pauseHotKeyID,
                                                   keyCode: pause.keyCode,
                                                   modifiers: pause.modifiers) { [weak self] in
            self?.togglePause()
        }
        if !pauseOK { issues.append("\(pause.display) could not be registered (another app may be using it).") }
        settings.shortcutIssue = issues.joined(separator: " ")
    }

    // MARK: - Pause

    private func togglePause() {
        settings.paused.toggle()
        store.flash(settings.paused ? "Monitoring paused" : "Monitoring resumed")
    }

    // MARK: - Main window

    private func makeMainWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 940, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "CLIPSTACK"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 720, height: 440)
        window.collectionBehavior.insert(.moveToActiveSpace)
        let hosting = NSHostingView(rootView: RootView())
        hosting.sizingOptions = [.minSize]
        window.contentView = hosting
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("ClipStackMainWindow")
        return window
    }

    func showMainWindow() {
        if mainWindow == nil {
            mainWindow = makeMainWindow()
        }
        store.resetForPresentation()
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
        // Ask the search field to focus once the window is key.
        DispatchQueue.main.async { [weak self] in
            self?.store.focusTick += 1
        }
    }

    func hideMainWindow() {
        mainWindow?.orderOut(nil)
        if settingsWindow?.isVisible != true {
            // Hiding the app returns keyboard focus to the previously active app, ready for ⌘V.
            NSApp.hide(nil)
        }
    }

    private func toggleMainWindow() {
        if let window = mainWindow, window.isVisible, window.isKeyWindow, NSApp.isActive {
            hideMainWindow()
        } else {
            showMainWindow()
        }
    }

    // MARK: NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === mainWindow {
            if !settings.keepRunning {
                NSApp.terminate(nil)
                return false
            }
            hideMainWindow()
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        if mainWindow?.isVisible != true {
            DispatchQueue.main.async {
                NSApp.hide(nil)
            }
        }
    }

    // MARK: - Keyboard handling inside the main window

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            return self.handleKeyDown(event)
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard let window = mainWindow, window.isKeyWindow, event.window === window else { return event }
        // Don't interfere with input-method composition (e.g. Hindi, Japanese) in the search field.
        if let textView = window.firstResponder as? NSTextView, textView.hasMarkedText() { return event }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let command = flags.contains(.command)

        switch event.keyCode {
        case 126: // ↑
            store.move(-1)
            return nil
        case 125: // ↓
            store.move(1)
            return nil
        case 36, 76: // Return, keypad Enter
            if store.copyCurrent() {
                hideMainWindow()
            }
            return nil
        case 53: // Esc
            hideMainWindow()
            return nil
        case 51, 117: // Delete, Forward Delete
            if store.query.isEmpty || command {
                store.deleteSelected()
                return nil
            }
            return event
        case 35 where command && !flags.contains(.shift) && !flags.contains(.option) && !flags.contains(.control): // ⌘P
            store.togglePinCurrent()
            return nil
        default:
            return event
        }
    }

    // MARK: - Clear history

    private func confirmClearHistory() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Clear clipboard history?"
        alert.informativeText = "This permanently deletes saved clipboard items from this Mac. It cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Clear (Keep Pinned)")
        alert.addButton(withTitle: "Clear Everything")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            store.clear(keepPinned: true)
        case .alertSecondButtonReturn:
            store.clear(keepPinned: false)
        default:
            break
        }
    }

    // MARK: - Settings window

    func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 580, height: 560),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "CLIPSTACK Settings"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView())
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        settings.refreshLaunchStatus()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
