import Darwin
import Foundation

/// 윈도우를 끌 때 쓰는 것들. 순서는 WindowsMode.shutDownWindows에 있다.
extension WineRunner {
    /// 사람이 켠 프로그램 가운데 아직 돌고 있는 것의 파일 이름(소문자)
    public func runningPrograms() -> Set<String> {
        Set(Leftovers.find(engine: engine.directory, bottle: bottle.directory).compactMap { pid in
            Leftovers.program(of: pid).flatMap { Leftovers.isUserProgram(command: $0) ? Self.fileName($0) : nil }
        })
    }

    /// 스팀이 켜져 있으면 스스로 끝나게 하고 기다린다. 스팀은 이때 로그인과 클라우드 저장을 마무리한다.
    public func quitSteam(timeout: TimeInterval = 30) {
        func isOpen() -> Bool { runningPrograms().contains("steam.exe") }
        guard isOpen() else { return }
        // 켜져 있는 스팀에 끝내라고 전하고 바로 끝나는 명령이다.
        let process = wineProcess([SteamInstall.program, "-shutdown"])
        guard (try? process.run()) != nil else { return }
        let end = Date().addingTimeInterval(timeout)
        while isOpen(), Date() < end { Thread.sleep(forTimeInterval: 0.2) }
    }

    /// 창 주인이 스팀 자신인지. 스팀은 창을 닫아도 뒤에 남으므로 따로 끝낸다. 스팀에 설치한 게임은 아니다.
    public static func isSteam(_ executable: String) -> Bool {
        ["steam.exe", "steamwebhelper.exe", "steamwebhelper_real.exe", "gameoverlayui.exe", "gameoverlayui64.exe"].contains(fileName(executable))
    }

    /// 스팀에 설치한 게임인지
    public static func isGame(_ executable: String) -> Bool { SteamLibrary.place(of: executable) != nil }

    /// 윈도우 경로나 명령에서 실행 파일 이름(소문자)
    public static func fileName(_ command: String) -> String {
        let path = command.range(of: ".exe", options: .caseInsensitive).map { command[..<$0.upperBound] } ?? command[...]
        return path.split(whereSeparator: { "\\/\"".contains($0) }).last.map { $0.lowercased() } ?? ""
    }
}

/// 종료하는 동안 창 목록을 보고 더 기다릴지 정한다.
public struct ShutdownCheck {
    /// 게임이 닫으라는 말에 답하지 않거나, 창을 닫은 프로그램이 마무리하는 것을 기다리는 시간. 진짜 윈도우처럼 이 뒤에는 그냥 끈다.
    public static let patience: TimeInterval = 15

    /// 사람이 답해야 하는 창. 저장할지 묻고 있을 수 있어 저절로 끄지 않는다.
    public let blocking: [BottleWindow]
    public let isDone: Bool

    /// asked: 닫으라고 한 프로그램의 파일 이름, running: 아직 돌고 있는 프로그램의 파일 이름
    public init(windows: [BottleWindow], asked: Set<String>, running: Set<String>, elapsed: TimeInterval) {
        let open = windows.filter { !WineRunner.isSteam($0.executable) && !$0.isQuiet }
        // 게임은 저장할지 묻는 대화 상자를 띄웠을 때만 기다린다.
        let asking = Set(open.filter(\.isDialog).map(\.executable))
        blocking = Self.mainWindows(windows).filter { !WineRunner.isGame($0.executable) || asking.contains($0.executable) }
        let isQuiet = open.isEmpty && asked.isDisjoint(with: running)
        isDone = blocking.isEmpty && (isQuiet || elapsed > Self.patience)
    }

    /// 닫으면 프로그램이 끝나는 창. 스팀과 알림은 뺀다. 주 창 없이 대화 상자처럼 보이는 창만 있는 프로그램은 그 창을 주 창으로 본다.
    public static func mainWindows(_ windows: [BottleWindow]) -> [BottleWindow] {
        let open = windows.filter { !WineRunner.isSteam($0.executable) && !$0.isQuiet }
        let withMain = Set(open.filter { !$0.isDialog }.map(\.executable))
        return open.filter { !$0.isDialog || !withMain.contains($0.executable) }
    }
}
