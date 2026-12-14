import AppKit
import Carbon.HIToolbox

/// Carbon のグローバルホットキー。押下と解放の両方を受け取れ、アクセシビリティ権限が要らない。
@MainActor
final class HotKeys {
    static let shared = HotKeys()

    typealias Handler = (_ pressed: Bool) -> Void

    private var handlers: [UInt32: Handler] = [:]
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var installed = false

    /// 同じ id の登録があれば置き換える。
    /// 登録できなかった（他のアプリが同じ組み合わせを使っている等）場合は false。
    @discardableResult
    func register(id: UInt32, keyCode: Int, modifiers: Int, handler: @escaping Handler) -> Bool {
        installHandlerIfNeeded()
        unregister(id: id)

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4B4F_4521), id: id) // "KOE!"
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs[id] = ref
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
        for id in Array(refs.keys) { unregister(id: id) }
    }

    private func installHandlerIfNeeded() {
        guard !installed else { return }
        installed = true
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
            )
            guard status == noErr else { return status }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let id = hotKeyID.id
            // Carbon のイベントはメインスレッドのランループで届く
            MainActor.assumeIsolated { HotKeys.shared.handlers[id]?(pressed) }
            return noErr
        }, specs.count, &specs, nil, nil)
    }
}
