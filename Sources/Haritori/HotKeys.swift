import Carbon.HIToolbox

/// Global hotkeys through Carbon: works without the Accessibility permission.
enum HotKeys {
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var refs: [EventHotKeyRef] = []
    private static var installed = false
    private static var nextID: UInt32 = 0

    /// Returns false when the key is already taken by another app.
    @discardableResult
    static func register(key: Int, modifiers: Int = 0, _ handler: @escaping () -> Void) -> Bool {
        if !installed {
            installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                // The periodic check can lag behind a game that has just gone full screen, so look again now.
                FullScreenGuard.check()
                if !FullScreenGuard.suspended { HotKeys.handlers[id.id]?() }
                return noErr
            }, 1, &spec, nil, nil)
        }
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: 0x534E_4C54, id: nextID),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs.append(ref)
        handlers[nextID] = handler
        return true
    }

    static func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        handlers = [:]
    }
}
