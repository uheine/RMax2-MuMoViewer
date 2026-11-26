import Carbon.HIToolbox

/// Globales Tastenkürzel über Carbon `RegisterEventHotKey`. Lebt so lange wie die App.
@MainActor
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let handler: () -> Void
    /// false, wenn das Kürzel schon von einer anderen App belegt ist.
    private(set) var isRegistered = false

    init(keyCode: UInt32, modifiers: UInt32, handler: @escaping () -> Void) {
        self.handler = handler
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, ctx in
            guard let ctx else { return OSStatus(eventNotHandledErr) }
            let me = Unmanaged<HotKey>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { me.handler() }
            return noErr
        }, 1, &spec, ctx, &handlerRef)
        let id = EventHotKeyID(signature: OSType(0x524B_4944), id: 1)  // 'RKID'
        isRegistered = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef) == noErr
    }

    isolated deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }

    static let recenter = (keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(controlKey | optionKey | cmdKey))
}
