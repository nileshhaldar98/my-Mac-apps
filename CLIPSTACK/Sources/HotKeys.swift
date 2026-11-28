import Foundation
import Carbon.HIToolbox

/// Global hotkeys via Carbon's RegisterEventHotKey.
/// This API does not need Accessibility or Input Monitoring permission.
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var handlerInstalled = false
    /// 'CLPS'
    private let signature: OSType = 0x434C_5053

    private init() {}

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { (_, event, _) -> OSStatus in
            guard let event = event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(event,
                                        EventParamName(kEventParamDirectObject),
                                        EventParamType(typeEventHotKeyID),
                                        nil,
                                        MemoryLayout<EventHotKeyID>.size,
                                        nil,
                                        &hotKeyID)
            if err != OSStatus(noErr) { return err }
            let id = hotKeyID.id
            DispatchQueue.main.async {
                HotKeyCenter.shared.fire(id)
            }
            return OSStatus(noErr)
        }, 1, &spec, nil, nil)
        handlerInstalled = (status == OSStatus(noErr))
        if !handlerInstalled {
            NSLog("CLIPSTACK: InstallEventHandler failed (\(status))")
        }
    }

    private func fire(_ id: UInt32) {
        handlers[id]?()
    }

    /// Registers (or re-registers) a hotkey. Returns false if macOS refused it
    /// (for example because another app already owns the same combination).
    @discardableResult
    func register(id: UInt32, keyCode: UInt32, modifiers: UInt32, handler: @escaping () -> Void) -> Bool {
        installHandlerIfNeeded()
        unregister(id: id)
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: signature, id: id)
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == OSStatus(noErr), let hotKeyRef = ref else {
            NSLog("CLIPSTACK: RegisterEventHotKey failed (\(status)) for id \(id)")
            return false
        }
        refs[id] = hotKeyRef
        handlers[id] = handler
        return true
    }

    func unregister(id: UInt32) {
        if let ref = refs.removeValue(forKey: id) {
            UnregisterEventHotKey(ref)
        }
        handlers[id] = nil
    }

    func unregisterAll() {
        for id in Array(refs.keys) {
            unregister(id: id)
        }
    }
}
