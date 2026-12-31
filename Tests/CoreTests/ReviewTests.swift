import Foundation
import Testing
@testable import Core

private var fm: FileManager { .default }

@Test func 기다리는_포트만_찾는다() throws {
    let socket = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(socket) }
    var address = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
    let port = try withUnsafeMutablePointer(to: &address) { pointer in
        try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            try #require(bind(socket, $0, size) == 0)
            try #require(getsockname(socket, $0, &size) == 0)
        }
        return Int(UInt16(bigEndian: pointer.pointee.sin_port))
    }
    #expect(!OpenFiles.listeningPorts([getpid()]).contains(port)) // 자리만 잡고 아직 기다리지 않는다.
    #expect(listen(socket, 1) == 0)
    #expect(OpenFiles.listeningPorts([getpid()]).contains(port))
    #expect(!OpenFiles.listeningPorts([getppid()]).contains(port)) // 다른 프로세스의 것으로 보지 않는다.
}

@Test func 로그는_새것_스무_개만_남고_쓰는_중인_것은_지우지_않는다() throws {
    let folder = fm.temporaryDirectory.appending(path: "winrunner-test-\(UUID().uuidString)").resolvingSymlinksInPath()
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: folder) }
    let files = (10..<40).reversed().map { folder.appending(path: "\($0).log") }
    for file in files { try Data("x".utf8).write(to: file) }
    let writing = try LogFiles.append(to: files[29])
    defer { try? writing.close() }
    LogFiles.tidy(files) { OpenFiles.paths([getpid()]) }
    #expect(Set(try fm.contentsOfDirectory(atPath: folder.path)) == Set(files[..<20].map(\.lastPathComponent) + ["10.log"]))
}

@Test func 큰_로그는_쓰는_중에도_가운데만_지운다() throws {
    let file = fm.temporaryDirectory.appending(path: "winrunner-test-\(UUID().uuidString).log")
    try Data().write(to: file)
    defer { try? fm.removeItem(at: file) }
    let log = try LogFiles.append(to: file)
    defer { try? log.close() }
    try log.write(contentsOf: Data(("시작" + String(repeating: "a", count: 5000) + "끝").utf8))
    #expect(!LogFiles.cut(file, over: 6000, head: 100, tail: 100))
    #expect(LogFiles.cut(file, over: 1000, head: 100, tail: 100))
    try log.write(contentsOf: Data("다음 줄".utf8))
    let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
    #expect(text.hasPrefix("시작aaa") && text.hasSuffix("aaa끝다음 줄") && text.contains("가운데를 지웠습니다") && text.utf8.count < 400)
}

@Test func 로그에_로그인_정보가_든_인자를_적지_않는다() {
    #expect(LogFiles.shown("C:\\Games\\a b.exe") == "C:\\Games\\a b.exe")
    #expect(LogFiles.shown("-noverifyfiles") == "-noverifyfiles" && LogFiles.shown("/S") == "/S")
    #expect(LogFiles.shown("https://a.com/login?token=1") == "https://…")
    #expect(LogFiles.shown("--token=abc") == "--token=…" && LogFiles.shown("abcdef") == "…")
}

@Test func 꺼진_이유가_큰_로그의_끝에_있어도_찾는다() throws {
    let file = fm.temporaryDirectory.appending(path: "winrunner-test-\(UUID().uuidString).log")
    defer { try? fm.removeItem(at: file) }
    let filler = String(repeating: "아무 줄\n", count: 400_000)
    try Data((filler + "wine: Unhandled page fault on read").utf8).write(to: file)
    #expect(FailureReason.find(in: file) == "프로그램이 도중에 멈췄습니다.")
    try Data(filler.utf8).write(to: file)
    #expect(FailureReason.find(in: file) == nil)
}

@Test func 켜져_있는_동안에는_닷넷_부품을_바꾸지_않는다() throws {
    let bottle = try makeBottle(), data = bottle.directory.appending(path: "share")
    defer { try? fm.removeItem(at: bottle.directory) }
    let target = bottle.prefix.appending(path: "drive_c/windows/mono/mono-2.0/a.txt")
    func engine(_ version: String) throws {
        try? fm.removeItem(at: data)
        let folder = data.appending(path: "mono/wine-mono-\(version)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(version.utf8).write(to: folder.appending(path: "a.txt"))
    }
    func now() -> String? { try? String(contentsOf: target, encoding: .utf8) }
    try engine("1")
    #expect(try SharedRuntimes.install(engine: data, prefix: bottle.prefix) { true }) // 없던 것은 켜져 있어도 넣는다.
    try engine("2")
    #expect(try !SharedRuntimes.install(engine: data, prefix: bottle.prefix) { true } && now() == "1")
    #expect(try SharedRuntimes.install(engine: data, prefix: bottle.prefix) { false } && now() == "2")
    let left = try fm.contentsOfDirectory(atPath: target.deletingLastPathComponent().deletingLastPathComponent().path)
    #expect(Set(left) == ["mono-2.0", "winrunner-mono-2.0"])
}

@Test func 이름이_같은_바로가기도_다른_것이면_모두_보인다() throws {
    let bottle = try makeBottle()
    defer { try? fm.removeItem(at: bottle.directory) }
    func add(_ menu: String, _ item: String, _ url: String) throws {
        let file = bottle.prefix.appending(path: "drive_c/\(menu)/Microsoft/Windows/Start Menu/Programs/\(item)")
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("[InternetShortcut]\nURL=\(url)\n".utf8).write(to: file)
    }
    let mine = "users/\(NSUserName())/AppData/Roaming"
    try add("ProgramData", "가나/설정.url", "a:1")
    try add("ProgramData", "다라/설정.url", "a:2")
    try add(mine, "다라/설정.url", "a:2") // 같은 것
    try add(mine, "설정.url", "a:3")
    try add(mine, "게임.url", "a:4")
    let installed = ProgramCatalog(bottle: bottle).installed
    #expect(installed.map(\.name).sorted() == ["게임", "설정", "설정 (가나)", "설정 (다라)"].sorted())
    #expect(Set(installed.map(\.id)).count == 4)
}

@Test func 이름을_바꿔도_확장자를_잃지_않는다() {
    #expect(BottleFiles.keepingType(of: "게임.exe", in: "게임 1.2") == "게임 1.2.exe")
    #expect(BottleFiles.keepingType(of: "게임.exe", in: "새 게임") == "새 게임.exe")
    #expect(BottleFiles.keepingType(of: "게임.exe", in: "새 게임.EXE") == "새 게임.EXE")
    #expect(BottleFiles.keepingType(of: "setup.exe", in: "setup.final") == "setup.final.exe")
    #expect(BottleFiles.keepingType(of: "game.exe", in: "game.exe.bak") == "game.exe.bak")
    #expect(BottleFiles.keepingType(of: "a.txt", in: "b.ini") == "b.ini")
    #expect(BottleFiles.keepingType(of: "a.txt", in: "보고서 1.2") == "보고서 1.2.txt")
    #expect(BottleFiles.keepingType(of: "Makefile", in: "a 1.2") == "a 1.2")
    #expect(BottleFiles.keepingType(of: "a.txt", in: " ") == "")
}

@Test func 탐색기의_고르기와_정렬() throws {
    let all = ["a", "b", "c", "d", "e"]
    var pick = FileSelection()
    pick.move(1, in: all); #expect(pick.ids == ["a"])
    pick.move(2, in: all); #expect(pick.ids == ["c"])
    pick.move(9, in: all); #expect(pick.ids == ["c"])
    pick.move(1, in: all, extending: true); pick.move(1, in: all, extending: true); #expect(pick.ids == ["c", "d", "e"])
    pick.move(-4, in: all, extending: true); #expect(pick.ids == ["a", "b", "c"])
    pick.click("e", in: all, toggling: true); #expect(pick.ids == ["a", "b", "c", "e"])
    pick.keep(["a", "b"]); #expect(pick.ids == ["a", "b"] && pick.cursor == nil)
    pick.click("d", in: all, extending: true); #expect(pick.ids == ["d"]) // 시작한 곳이 가려졌으면 그것만 고른다.

    func item(_ name: String, _ size: Int, _ day: Double, folder: Bool = false) -> BottleFiles.Item {
        .init(url: URL(filePath: "/" + name), isFolder: folder, size: size, modified: Date(timeIntervalSince1970: day))
    }
    let items = [item("나", 5, 3), item("가", 9, 1), item("다", 1, 2), item("폴더", 0, 0, folder: true)]
    var order = BottleFiles.Order()
    func names() -> String { items.sorted(by: order.comes).map(\.name).joined() }
    #expect(names() == "폴더가나다")
    order.choose(.name); #expect(names() == "폴더다나가")
    order.choose(.date); #expect(names() == "폴더나다가")
    order.choose(.size); #expect(names() == "폴더가나다")
    order.choose(.size); #expect(names() == "폴더다나가")
}

@Test func 제목만_바뀐_창은_같은_창으로_본다() throws {
    func window(_ flags: String, _ x: Int, _ title: String) throws -> BottleWindow {
        try #require(BottleWindow(line: "W\t65\t\(flags)\t\(x)\t20\t300\t200\tC:\\a.exe\t\(title)"))
    }
    let old = try window("fc", 10, "받는 중 5%")
    #expect(old.isSame(exceptTitle: try window("fc", 10, "받는 중 6%")))
    #expect(!old.isSame(exceptTitle: try window("fc", 11, "받는 중 5%")))
    #expect(!old.isSame(exceptTitle: try window("c", 10, "받는 중 5%")))
}
