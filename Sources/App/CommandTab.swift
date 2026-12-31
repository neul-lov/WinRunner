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

    nonisolated static var isMacEnabled: Bool { enabled(keys).count == keys.count }

    /// 끄기 전에 켜져 있던 것을 적어 두는 이름. 다른 창 전환 앱이 이미 꺼 둔 것까지 켜지 않으려고 적는다.
    private static let saved = "commandTab.mac"
    private static var taken: [Int32]?

    /// 앱을 켤 때 부른다. 지난번에 되돌리지 못하고 꺼졌으면 되돌리고, 아니면 맥의 설정을 건드리지 않는다.
    static func restoreIfNeeded() {
        let store = UserDefaults.standard
        if let left = store.array(forKey: saved) as? [Int] { set(left.map(Int32.init), enabled: true) }
        // 이 기록이 없던 옛 버전이 끈 채로 멈췄을 수 있어 처음 한 번은 켠다.
        else if !store.bool(forKey: saved + ".known") { set(keys, enabled: true) }
        store.removeObject(forKey: saved)
        store.set(true, forKey: saved + ".known")
    }

    static func giveBack() {
        guard let old = taken else { return }
        set(old, enabled: true)
        taken = nil
        UserDefaults.standard.removeObject(forKey: saved)
    }

    /// Option+Esc(말하기, 자동 완성)와 Command+Esc(게임 오버레이). 켜져 있으면 창 전환 화면의 Esc를 맥이 먼저 가져간다.
    private nonisolated static let escapes: [Int32] = [58, 177, 260]
    private static var takenEscapes: [Int32] = []

    private nonisolated static var enabledEscapes: [Int32] { enabled(escapes) }

    private nonisolated static func enabled(_ keys: [Int32]) -> [Int32] {
        typealias Function = @convention(c) (Int32) -> Bool
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSIsSymbolicHotKeyEnabled") else { return [] }
        return keys.filter(unsafeBitCast(symbol, to: Function.self))
    }

    /// 시스템에 이 함수가 없으면 false. 그때는 Option+Tab만 쓴다.
    @discardableResult
    private nonisolated static func set(_ keys: [Int32], enabled: Bool) -> Bool {
        typealias Function = @convention(c) (Int32, Bool) -> Int32
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSSetSymbolicHotKeyEnabled") else { return false }
        return keys.map { unsafeBitCast(symbol, to: Function.self)($0, enabled) == 0 }.allSatisfy { $0 }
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
        let old = taken ?? enabled(keys)
        if lifeline == nil {
            let process = Process(), pipe = Pipe()
            process.executableURL = Bundle.main.executableURL
            process.arguments = [guardArgument] + old.map(String.init)
            process.standardInput = pipe
            guard (try? process.run()) != nil else { return false }
            lifeline = pipe
        }
        taken = old
        UserDefaults.standard.set(old.map(Int.init), forKey: saved)
        return set(keys, enabled: false)
    }

    /// 앱이 끝나 파이프가 끊길 때까지 기다렸다가 되돌린다.
    nonisolated static func runGuard() {
        signal(SIGINT, SIG_IGN)
        // 사용자가 원래 꺼 둔 것은 켜지 않는다.
        let escapes = enabledEscapes, tabs = CommandLine.arguments.compactMap { Int32($0) }.filter(keys.contains)
        _ = try? FileHandle.standardInput.readToEnd()
        set(tabs, enabled: true)
        set(escapes, enabled: true)
    }
}
