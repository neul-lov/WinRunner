import Foundation
import notify

/// 지금 윈도우 모드인지를 Wine 프로그램에 알린다. 받는 쪽은 engine/winemac-windows-mode.patch다.
///
/// 윈도우 모드라고 알린 동안에만 Wine 창이 보인다. 이 앱이 꺼지거나 강제로 끝나면 macOS가 알려 주므로 창은 스스로 숨는다.
public enum ModeSignal {
    /// 시험용 앱이 진짜 앱의 창을 보이거나 숨기지 않게 이름을 나눈다.
    public static let name = appID.hasSuffix(".debug") ? appID + ".mode" : "local.winrunner.app.mode"

    /// WinRunner의 번들 ID. 안에 든 작업 관리자 지킴이의 ID는 여기에 .tasks가 붙는다.
    public static var appID: String {
        let id = Bundle.main.bundleIdentifier ?? "local.winrunner.app"
        return id.hasSuffix(".tasks") ? String(id.dropLast(6)) : id
    }

    private static let mode = register(name), drag = register(name + ".drag")

    private static func register(_ name: String) -> Int32 {
        var token: Int32 = NOTIFY_TOKEN_INVALID
        notify_register_check(name, &token)
        return token
    }

    public static func publish(windowsMode: Bool) {
        notify_set_state(mode, UInt64(getpid()) << 1 | (windowsMode ? 1 : 0))
        notify_post(name)
    }

    /// Wine 창을 직접 옮긴다. 위치는 주 화면 왼쪽 위에서 잰 창의 왼쪽 위. nil이면 끌기가 끝난 것이다.
    /// 도우미를 거치면 창이 마우스를 늦게 따라온다. 늦게 받은 쪽은 마지막 위치만 읽는다.
    public static func drag(window: Int, to position: CGPoint?) {
        notify_set_state(drag, state(window: window, position))
        notify_post(name + ".drag")
    }

    /// Wine 프로그램마다 자기 창을 찍어 보틀의 winrunner-previews 폴더에 넣게 한다. 받는 쪽은 engine/winemac-previews.patch다.
    public static func askForPreviews() { notify_post(name + ".preview") }

    static func state(window: Int, _ position: CGPoint?) -> UInt64 {
        func half(_ value: CGFloat?) -> UInt64 {
            let number = value.map { Int16(max(-32767, min(32767, $0.rounded()))) } ?? .min
            return UInt64(UInt16(bitPattern: number))
        }
        return UInt64(UInt32(truncatingIfNeeded: window)) << 32 | half(position?.x) << 16 | half(position?.y)
    }
}
