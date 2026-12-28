import Foundation
import Testing
@testable import Core

private var fm: FileManager { .default }

@Test func 잘려서_온_창_목록도_읽는다() throws {
    var parser = WindowListParser()
    let line = "W\t65644\tfx\t0\t35\t908\t681\tC:\\windows\\system32\\notepad.exe\t제목 없음 - 메모장\n"
    let bytes = Data((line + "END\n").utf8)
    let half = parser.feed(bytes.prefix(70))
    #expect(half == nil) // 한글 한 글자의 중간일 수도 있는 곳에서 자른다.
    let rest = parser.feed(bytes.dropFirst(70))
    let windows = try #require(rest)
    #expect(windows.map(\.title) == ["제목 없음 - 메모장"])
    #expect(windows[0].id == 65644 && windows[0].isFocused && windows[0].isMaximized && !windows[0].isMinimized)
    #expect(windows[0].frame == CGRect(x: 0, y: 35, width: 908, height: 681))
    let empty = parser.feed(Data("END\n".utf8))
    #expect(empty == [])
    let broken = parser.feed(Data("깨진 줄\nEND\n".utf8))
    #expect(broken == [])
}

@Test func 바로가기에서_프로그램을_찾는다() throws {
    let root = fm.temporaryDirectory.appending(path: "winrunner-test-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: root) }
    let config = BottleConfig(id: "b", name: "b", createdAt: Date(), engineID: "e", engineVersion: "1")
    let bottle = Bottle(config: config, directory: root)
    let menu = "ProgramData/Microsoft/Windows/Start Menu/Programs/"
    for file in [menu + "Steam/Steam.lnk", menu + "Steam/desktop.ini", "users/me/Desktop/내 게임.url",
                 "users/me/Desktop/a b.exe", "users/me/Desktop/folder/deep.exe"] {
        let url = bottle.prefix.appending(path: "drive_c/" + file)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
    }
    let catalog = ProgramCatalog(bottle: bottle)
    #expect(catalog.installed.map(\.name) == ["Steam"])
    #expect(catalog.installed[0].command == "start.exe")
    #expect(catalog.installed[0].arguments
        == ["C:\\ProgramData\\Microsoft\\Windows\\Start Menu\\Programs\\Steam\\Steam.lnk"])
    #expect(Set(catalog.desktop.map(\.name)) == ["a b", "내 게임"])
    #expect(catalog.desktop.first { $0.name == "a b" }?.command == "C:\\users\\me\\Desktop\\a b.exe")
}

private actor Seen {
    var windows: [BottleWindow] = []
    var ended = false
    func set(_ new: [BottleWindow]) { windows = new }
    func end() { ended = true }
}

/// 진짜 Wine에서 도우미가 창을 찾고, 바꾸고, 닫는지 본다. 화면에 메모장이 잠깐 뜬다.
@Test(.enabled(if: !Workspace.standard().listEngines().isEmpty), .timeLimit(.minutes(3)))
func 도우미가_창을_찾고_닫는다() async throws {
    let engine = try #require(Workspace.standard().listEngines().first)
    let root = fm.temporaryDirectory.appending(path: "winrunner-test-\(UUID().uuidString)")
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let ws = Workspace(root: root)
    let runner = WineRunner(workspace: ws, bottle: try ws.createBottle(name: "시험", engine: engine), engine: engine)
    defer { try? runner.forceStop() }

    // 공백이 있는 바탕화면 프로그램이 start.exe로도 열리는지 함께 본다.
    let file = runner.bottle.prefix.appending(path: "drive_c/a b.txt")
    try Data("hi".utf8).write(to: file)
    let seen = Seen()
    let helper = try runner.startHelper { w in Task { await seen.set(w) } } onExit: { Task { await seen.end() } }
    try runner.start("start.exe", arguments: ["C:\\a b.txt"]) { _ in }

    func wait(_ what: String, until done: ([BottleWindow]) -> Bool) async throws -> BottleWindow? {
        for _ in 0..<150 {
            let now = await seen.windows
            if done(now) { return now.first }
            try await Task.sleep(for: .milliseconds(200))
        }
        Issue.record("시간 초과: \(what)")
        return nil
    }
    let window = try #require(try await wait("열기") { !$0.isEmpty })
    #expect(window.title.contains("a b"))
    #expect(window.executable.lowercased().hasSuffix("notepad.exe"))
    helper.send(.minimize(window.id))
    _ = try await wait("최소화") { $0.first?.isMinimized == true }
    helper.send(.activate(window.id))
    _ = try await wait("되돌리기") { $0.first?.isMinimized == false }
    helper.send(.close(window.id))
    _ = try await wait("닫기") { $0.isEmpty }
    helper.stop()
    for _ in 0..<50 where await !seen.ended { try await Task.sleep(for: .milliseconds(100)) }
    #expect(await seen.ended)
}
