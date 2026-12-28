import Carbon.HIToolbox

/// 다른 프로그램이 앞에 있어도 받는 전역 단축키 Control+Option+M. 손쉬운 사용 권한이 필요 없다.
@MainActor
final class HotKey {
    private static var action: (() -> Void)?
    private var reference: EventHotKeyRef?

    /// 다른 앱이 이미 쓰는 단축키면 nil
    init?(action: @escaping () -> Void) {
        Self.action = action
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKey.action?() }
            return noErr
        }, 1, &pressed, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x57_52_55_4E), id: 1)
        guard installed == noErr,
              RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | optionKey), id,
                                  GetApplicationEventTarget(), 0, &reference) == noErr else { return nil }
    }
}
