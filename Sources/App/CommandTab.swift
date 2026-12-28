import CoreGraphics
import Darwin
import Foundation

/// 맥의 Command+Tab을 잠시 끈다. 윈도우 모드에서 같은 단축키로 윈도우 창만 보여 주기 위해서다.
///
/// 공개된 방법은 이 앱이 활성일 때만 듣는데, 윈도우 모드에서는 보통 Wine이 활성이다. 그래서 공개되지 않은 시스템 함수를 쓴다.
/// 끈 상태는 앱이 갑자기 꺼져도 남을 수 있어, 파이프가 끊기면 다시 켜 주는 작은 프로세스를 함께 띄운다.
@MainActor
enum CommandTab {
    nonisolated static let guardArgument = "--restore-command-tab"
    private static var lifeline: Pipe?

    /// Command+Tab, Command+Shift+Tab
    private nonisolated static let keys: [Int32] = [1, 2]

    /// 시스템에 이 함수가 없으면 false. 그때는 Option+Tab만 쓴다.
    @discardableResult
    nonisolated static func setMac(enabled: Bool) -> Bool {
        typealias Function = @convention(c) (Int32, Bool) -> Int32
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSSetSymbolicHotKeyEnabled") else { return false }
        let set = unsafeBitCast(symbol, to: Function.self)
        return keys.allSatisfy { set($0, enabled) == 0 }
    }

    nonisolated static var isMacEnabled: Bool {
        typealias Function = @convention(c) (Int32) -> Bool
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSIsSymbolicHotKeyEnabled") else { return true }
        return keys.allSatisfy(unsafeBitCast(symbol, to: Function.self))
    }

    /// Option+Esc(말하기, 자동 완성)와 Command+Esc(게임 오버레이). 켜져 있으면 창 전환 화면의 Esc를 맥이 먼저 가져간다.
    private nonisolated static let escapes: [Int32] = [58, 177, 260]
    private static var takenEscapes: [Int32] = []

    private nonisolated static var enabledEscapes: [Int32] {
        typealias Function = @convention(c) (Int32) -> Bool
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSIsSymbolicHotKeyEnabled") else { return [] }
        return escapes.filter(unsafeBitCast(symbol, to: Function.self))
    }

    private nonisolated static func set(_ keys: [Int32], enabled: Bool) {
        typealias Function = @convention(c) (Int32, Bool) -> Int32
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSSetSymbolicHotKeyEnabled") else { return }
        keys.forEach { _ = unsafeBitCast(symbol, to: Function.self)($0, enabled) }
    }

    /// 창 전환 화면이 떠 있는 동안만 끈다. 되돌려 줄 프로세스가 없으면 끄지 않는다.
    static func takeEscape() {
        guard lifeline != nil, takenEscapes.isEmpty else { return }
        takenEscapes = enabledEscapes
        set(takenEscapes, enabled: false)
    }

    static func returnEscape() {
        set(takenEscapes, enabled: true)
        takenEscapes = []
    }

    /// 되돌려 줄 프로세스를 띄우지 못하면 끄지 않는다.
    static func takeOver() -> Bool {
        if lifeline == nil {
            let process = Process(), pipe = Pipe()
            process.executableURL = Bundle.main.executableURL
            process.arguments = [guardArgument]
            process.standardInput = pipe
            guard (try? process.run()) != nil else { return false }
            lifeline = pipe
        }
        return setMac(enabled: false)
    }

    /// 앱이 끝나 파이프가 끊길 때까지 기다렸다가 되돌린다.
    nonisolated static func runGuard() {
        signal(SIGINT, SIG_IGN)
        let escapes = enabledEscapes // 사용자가 원래 꺼 둔 것은 켜지 않는다.
        _ = try? FileHandle.standardInput.readToEnd()
        setMac(enabled: true)
        set(escapes, enabled: true)
    }
}
