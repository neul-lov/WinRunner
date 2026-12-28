import Carbon.HIToolbox

/// 다른 프로그램이 앞에 있어도 받는 전역 단축키. 손쉬운 사용 권한이 필요 없다.
@MainActor
final class HotKey {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var handlerInstalled = false
    private static var nextID: UInt32 = 1
    private var reference: EventHotKeyRef?
    let id: UInt32

    /// 다른 앱이 이미 쓰는 단축키면 nil
    init?(_ key: Int, _ modifiers: Int, action: @escaping () -> Void) {
        id = Self.nextID
        Self.nextID += 1
        if !Self.handlerInstalled {
            var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            Self.handlerInstalled = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hotKey = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
                let id = hotKey.id
                MainActor.assumeIsolated { HotKey.fire(id) }
                return noErr
            }, 1, &pressed, nil, nil) == noErr
        }
        guard Self.handlerInstalled,
              RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: OSType(0x57_52_55_4E), id: id),
                                  GetApplicationEventTarget(), 0, &reference) == noErr else { return nil }
        Self.actions[id] = action
    }

    func remove() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        Self.actions[id] = nil
    }

    static func fire(_ id: UInt32) { actions[id]?() }
}
