import Foundation
import Testing
@testable import Core

private let notepad = "C:\\windows\\notepad.exe", steam = "C:\\Program Files (x86)\\Steam\\steam.exe"
private let game = "C:\\Program Files (x86)\\Steam\\steamapps\\common\\Game\\Game.exe"

private func window(_ program: String, _ flags: String = "c") -> BottleWindow {
    BottleWindow(line: "W\t1\t\(flags)\t0\t0\t10\t10\t\(program)\t제목")!
}

private func check(_ windows: [BottleWindow], asked: Set<String> = [], running: Set<String> = [], after elapsed: TimeInterval) -> ShutdownCheck {
    ShutdownCheck(windows: windows, asked: asked, running: running, elapsed: elapsed)
}

@Test func shutdownWaitsForPeopleButNotForGames() {
    // 저장할지 묻고 있을 수 있는 앱은 아무리 오래 걸려도 저절로 끄지 않는다.
    #expect(!check([window(notepad)], after: 1000).isDone)
    #expect(check([window(notepad)], after: 1).blocking.count == 1)
    // 게임은 잠시만 기다린다. 대화 상자를 띄운 게임은 기다린다.
    #expect(!check([window(game)], after: 1).isDone)
    #expect(check([window(game)], after: 1).blocking.isEmpty)
    #expect(check([window(game)], after: 16).isDone)
    #expect(!check([window(game), window(game, "o")], after: 16).isDone)
    // 주 창 없이 대화 상자 같은 창만 띄우는 앱도 기다린다. 알림은 기다리지 않는다.
    #expect(!check([window(notepad, "o")], after: 1000).isDone)
    #expect(check([window(notepad, "q")], after: 0).isDone)
    // 스팀은 창이 있어도 따로 끝낸다.
    #expect(check([window(steam)], after: 0).isDone)
}

@Test func shutdownLetsClosedProgramsFinishSaving() {
    #expect(!check([], asked: ["game.exe"], running: ["game.exe", "steam.exe"], after: 1).isDone)
    #expect(check([], asked: ["game.exe"], running: ["steam.exe"], after: 1).isDone)
    #expect(check([], asked: ["game.exe"], running: ["game.exe"], after: 16).isDone)
}

@Test func readsProgramNames() {
    #expect(WineRunner.fileName(steam + " -- steam://rungameid/1") == "steam.exe")
    #expect(WineRunner.isSteam("C:\\x\\SteamWebHelper_real.exe"))
    #expect(!WineRunner.isSteam(game))
    #expect(WineRunner.isGame(game))
}
