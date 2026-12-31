import Foundation
import Testing
@testable import Core

private var fm: FileManager { .default }

func makeBottle() throws -> Bottle {
    let root = fm.temporaryDirectory.appending(path: "winrunner-test-\(UUID().uuidString)").resolvingSymlinksInPath()
    let bottle = Bottle(config: BottleConfig(id: "b", name: "b", createdAt: Date(), engineID: "e", engineVersion: "1"), directory: root)
    for folder in ["windows/system32", "users/\(NSUserName())/Desktop", "users/Public/Desktop", "Games"] {
        try fm.createDirectory(at: bottle.prefix.appending(path: "drive_c/" + folder), withIntermediateDirectories: true)
    }
    return bottle
}

@Test func 잘려서_온_창_목록과_아이콘도_읽는다() throws {
    var parser = HelperParser()
    let bytes = Data("W\t65644\tfxcnzs\t0\t35\t908\t681\tC:\\windows\\system32\\notepad.exe\t제목 없음 - 메모장\nEND\n".utf8)
    for cut in 1..<bytes.count { // 한글 한 글자의 중간에서도 잘릴 수 있다.
        let messages = parser.feed(bytes.prefix(cut)) + parser.feed(bytes.dropFirst(cut))
        guard case .windows(let windows) = messages.first, messages.count == 1 else { Issue.record("\(cut)"); return }
        #expect(windows.map(\.title) == ["제목 없음 - 메모장"])
        #expect(windows[0].id == 65644 && windows[0].isFocused && windows[0].isMaximized && !windows[0].isMinimized)
        #expect(windows[0].hasCaption && windows[0].canMinimize && windows[0].canMaximize && windows[0].canResize && !windows[0].isDialog)
        #expect(windows[0].frame == CGRect(x: 0, y: 35, width: 908, height: 681))
    }
    let broken = parser.feed(Data("깨진 줄\nI\t하나\nEND\n".utf8))
    #expect(broken == [.windows([])])
    let icons = parser.feed(Data("I\t7\t1\t00ff10a0\nI\t8\t0\t\nI\t9\t1\t00ff\n".utf8))
    guard icons.count == 3, case .icon(7, let icon?) = icons[0] else { Issue.record("아이콘"); return }
    #expect(icon.side == 1 && Array(icon.pixels) == [0, 255, 16, 160])
    #expect(icons[1] == .icon(request: 8, nil) && icons[2] == .icon(request: 9, nil))
}

@Test func 바로가기에서_프로그램을_찾는다() throws {
    let bottle = try makeBottle()
    defer { try? fm.removeItem(at: bottle.directory) }
    let menu = bottle.prefix.appending(path: "drive_c/ProgramData/Microsoft/Windows/Start Menu/Programs/Steam")
    try fm.createDirectory(at: menu, withIntermediateDirectories: true)
    for file in ["Steam.lnk", "desktop.ini"] { try Data().write(to: menu.appending(path: file)) }
    let catalog = ProgramCatalog(bottle: bottle)
    #expect(catalog.installed.map(\.name) == ["Steam"])
    #expect(catalog.installed[0].command == "start.exe")
    #expect(catalog.installed[0].arguments
        == ["C:\\ProgramData\\Microsoft\\Windows\\Start Menu\\Programs\\Steam\\Steam.lnk"])
}

@Test func 바로가기의_아이콘_위치를_읽는다() throws {
    let steam = Data("[InternetShortcut]\r\nURL=steam://rungameid/1\r\nIconFile=C:\\Steam\\a.ico\r\nIconIndex=2\r\n".utf8)
    #expect(Shortcut(url: steam)?.icon == .init(path: "C:\\Steam\\a.ico", index: 2))
    #expect(Shortcut(url: Data("아무 글".utf8)) == nil)

    // 아이콘 위치(유니코드)만 있는 가장 작은 .lnk
    var lnk = [UInt8](repeating: 0, count: 0x4C)
    lnk[0] = 0x4C; lnk[0x14] = 0x40 | 0x80; lnk[0x38] = 3
    let path = Array("C:\\게임\\a.exe".utf16)
    lnk += [UInt8(path.count), 0] + path.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] }
    #expect(Shortcut(lnk: Data(lnk))?.icon == .init(path: "C:\\게임\\a.exe", index: 3))
    for length in 0..<lnk.count { #expect(Shortcut(lnk: Data(lnk.prefix(length)))?.icon == nil) } // 잘린 파일에도 죽지 않는다.
}

@Test func 파일은_드라이브_안에서만_바꾼다() throws {
    let bottle = try makeBottle()
    defer { try? fm.removeItem(at: bottle.directory) }
    let files = BottleFiles(bottle: bottle), games = files.drive.appending(path: "Games")
    let outside = bottle.directory.appending(path: "outside")
    try fm.createDirectory(at: outside, withIntermediateDirectories: true)
    try Data("x".utf8).write(to: outside.appending(path: "secret.txt"))
    let link = games.appending(path: "link")
    try fm.createSymbolicLink(at: link, withDestinationURL: outside)

    #expect(throws: (any Error).self) { try files.list(link) }
    #expect(throws: (any Error).self) { try files.create(folder: true, named: "a", in: link) }
    #expect(throws: (any Error).self) { try files.rename(link.appending(path: "secret.txt"), to: "b.txt") }
    #expect(throws: (any Error).self) { try files.trash(link.appending(path: "secret.txt")) }
    #expect(throws: (any Error).self) { try files.paste([outside], into: games, moving: true) }
    #expect(files.folder(at: "C:\\..\\..") == nil && files.folder(at: "C:\\Games\\link") == nil && files.folder(at: "Z:\\") == nil)
    #expect(fm.fileExists(atPath: outside.appending(path: "secret.txt").path))

    for name in ["windows", "users"] {
        #expect(throws: (any Error).self) { try files.trash(files.drive.appending(path: name)) }
    }
    #expect(throws: (any Error).self) { try files.rename(files.drive.appending(path: "Windows/system32"), to: "x") }
    for name in ["", "..", "a/b", "a\\b", "con?", "a."] {
        #expect(throws: (any Error).self) { try files.create(folder: false, named: name, in: games) }
    }
}

@Test func 파일을_만들고_복사하고_옮긴다() throws {
    let bottle = try makeBottle()
    defer { try? fm.removeItem(at: bottle.directory) }
    let files = BottleFiles(bottle: bottle)
    let games = try #require(files.folder(at: "c:\\games"))
    let first = try files.create(folder: false, named: "새 문서.txt", in: games)
    let second = try files.create(folder: false, named: "새 문서.txt", in: games)
    #expect(second.lastPathComponent == "새 문서 (2).txt")
    #expect(files.windowsPath(first) == "C:\\Games\\새 문서.txt")
    #expect(throws: (any Error).self) { try files.rename(second, to: "새 문서.txt") }
    let folder = try files.create(folder: true, named: "저장", in: games)
    #expect(throws: (any Error).self) { try files.paste([folder], into: folder, moving: false) }
    try files.paste([first, second], into: folder, moving: false)
    try files.paste([first], into: folder, moving: true)
    #expect(try files.list(folder).count == 3)
    #expect(try files.list(games).map(\.name) == ["저장", "새 문서 (2).txt"])
    let engine = Engine(manifest: EngineManifest(id: "e", name: "e", version: "1", cpuMode: .rosetta, supports32Bit: true, directXVersions: [], winePath: "w", wineserverPath: "s"), directory: bottle.directory)
    let runner = WineRunner(workspace: Workspace(root: bottle.directory), bottle: bottle, engine: engine)
    #expect(runner.startFolder(for: "C:\\Games\\a b.exe").lastPathComponent == "Games")
    #expect(runner.startFolder(for: "notepad.exe").lastPathComponent == NSUserName())
    #expect(files.userFolder("Desktop").path.hasSuffix("users/\(NSUserName())/Desktop"))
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
    let helper = try runner.startHelper { message in
        if case .windows(let w) = message { Task { await seen.set(w) } }
    } onExit: { Task { await seen.end() } }
    try runner.start("start.exe", arguments: ["C:\\a b.txt"]) { _, _ in }

    func wait(_ what: String, until done: ([BottleWindow]) -> Bool) async throws -> BottleWindow? {
        for _ in 0..<150 {
            let now = await seen.windows
            if done(now) { return now.first }
            try await Task.sleep(for: .milliseconds(200))
        }
        Issue.record("시간 초과: \(what)")
        return nil
    }
    let window = try #require(try await wait("열기") { $0.first?.title.contains("a b") == true }) // 메모장은 창을 먼저 띄우고 제목을 바꾼다.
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

@Test func 옆으로_쓸어야만_넘어간다() {
    func swipe(_ moves: [(Double, Double)]) -> Swipe {
        moves.reduce(into: Swipe()) { $0.add($1.0, $1.1) }
    }
    #expect(swipe([(-80, 5), (-90, -10)]).passed(150))
    #expect(!swipe([(-80, 0), (70, 0), (-90, 0)]).passed(150)) // 되돌아온 만큼은 뺀다.
    #expect(!swipe([(100, 60), (100, -60)]).passed(150)) // 위아래로 흔든 것
}

@Test func 사용자_폴더는_지우거나_옮기지_못한다() throws {
    let bottle = try makeBottle(), files = BottleFiles(bottle: bottle)
    defer { try? fm.removeItem(at: bottle.directory) }
    let user = files.drive.appending(path: "users/\(NSUserName())")
    #expect(throws: (any Error).self) { try files.rename(user, to: "x") }
    #expect(throws: (any Error).self) { try files.trash(files.userFolder("Desktop")) }
    let note = try files.create(folder: false, named: "메모.txt", in: files.userFolder("Desktop"))
    try files.rename(note, to: "글.txt")
    #expect(files.exists("C:\\users\\\(NSUserName())\\Desktop\\글.txt") && !files.exists("C:\\없음") && !files.exists("C:\\..\\..\\x"))
    // 시스템 폴더의 파일은 옮길 수 없지만 복사해 올 수는 있다.
    let system = files.drive.appending(path: "windows/a.ini")
    try Data("a".utf8).write(to: system)
    #expect(throws: (any Error).self) { try files.paste([system], into: files.userFolder("Desktop"), moving: true) }
    try files.paste([system], into: files.userFolder("Desktop"), moving: false)
    #expect(files.exists("C:\\users\\\(NSUserName())\\Desktop\\a.ini") && fm.fileExists(atPath: system.path))
}

@Test func 실행_창의_글을_나눈다() {
    func split(_ text: String, _ files: [String] = []) -> [String] {
        let r = BottleProgram.command(typed: text) { files.contains($0) }
        return [r.program] + r.arguments
    }
    #expect(split("notepad") == ["notepad"])
    #expect(split("cmd  /c dir") == ["cmd", "/c", "dir"])
    #expect(split("\"C:\\Program Files\\a.exe\" -x \"\"") == ["C:\\Program Files\\a.exe", "-x", ""])
    #expect(split("C:\\Program Files\\a.exe", ["C:\\Program Files\\a.exe"]) == ["C:\\Program Files\\a.exe"])
}

@Test func 열린_창이_어느_프로그램의_것인지_안다() {
    var steam = BottleProgram(name: "Steam", kind: .installed, command: "start.exe", arguments: ["C:\\a\\Steam.lnk"])
    #expect(!steam.owns(executable: "C:\\windows\\system32\\start.exe"))
    steam.target = "C:\\Program Files (x86)\\Steam\\Steam.exe"
    #expect(steam.owns(executable: "C:\\Program Files (x86)\\Steam\\bin\\cef\\cef.win64\\steamwebhelper_real.exe"))
    #expect(!steam.owns(executable: "C:\\Program Files (x86)\\Steam\\steamapps\\common\\g\\g.exe"))
    let notepad = BottleProgram.builtIn.first { $0.kind == .notepad }!
    #expect(notepad.owns(executable: "C:\\windows\\system32\\notepad.exe") && !notepad.owns(executable: "C:\\mynotepad.exe"))
}

@Test func 윈도우_프로그램이_연_주소만_받는다() throws {
    let bottle = try makeBottle()
    defer { try? fm.removeItem(at: bottle.directory) }
    let folder = bottle.prefix.appending(path: "drive_c/winrunner")
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let pipe = folder.appending(path: "links"), secret = "https://example.com/a?b=1&c='$(id)'"
    func send(_ text: String) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        // winebrowser가 명령을 나누는 방법을 그대로 따른 모양
        let inner = WebLinks.receiver.dropFirst("/bin/sh -c \"".count).dropLast().replacingOccurrences(of: "\\\"", with: "\"")
        process.arguments = ["-c", inner, text]
        process.environment = ["WINEPREFIX": bottle.prefix.path]
        try process.run(); process.waitUntilExit()
    }
    // 앱이 없으면 기다리지도, 파일을 만들지도 않는다.
    try send(secret)
    #expect(!fm.fileExists(atPath: pipe.path) && !WebLinks.receiver.contains(","))
    // 예전 버전이 남긴 파일은 지우고 파이프로 바꾼다.
    try Data(secret.utf8).write(to: pipe)
    try Data(secret.utf8).write(to: pipe.appendingPathExtension("taken"))
    let links = WebLinks(bottle: bottle)
    #expect(try links.take().isEmpty && fm.contentsOfDirectory(atPath: folder.path) == ["links"])
    #expect(try fm.attributesOfItem(atPath: pipe.path)[.type] as? FileAttributeType == .typeUnknown)
    try send(secret); try send("file:///etc/passwd"); try send("steam://run/1")
    #expect(links.take().map(\.scheme) == ["https"] && links.take().isEmpty)
    // 프로그램이 파이프를 지우거나 파일로 바꿔도 다시 이어진다.
    try fm.removeItem(at: pipe); try Data("x".utf8).write(to: pipe)
    _ = links.take()
    try send("https://example.com/2")
    #expect(links.take().map(\.path) == ["/2"])
}

@Test func 받을_파일의_이름이_겹치거나_길어도_자리를_찾는다() throws {
    let bottle = try makeBottle(), files = BottleFiles(bottle: bottle)
    defer { try? fm.removeItem(at: bottle.directory) }
    let first = try files.newDownload(named: "a.exe")
    #expect(try files.newDownload(named: "a.exe", taken: [first]).lastPathComponent == "a (2).exe")
    // 뒤에서 120자를 남기면 점으로 시작하는 이름
    let long = try files.newDownload(named: String(repeating: "가", count: 50) + "." + String(repeating: "b", count: 115) + ".exe")
    #expect(long.lastPathComponent == String(repeating: "b", count: 115) + ".exe")
    #expect(try files.newDownload(named: "...").lastPathComponent == "받은 파일")
}

@Test func 창_전환_화면의_줄_나누기() {
    let area = CGSize(width: 1264, height: 822)
    let few = SwitcherLayout(aspects: [1.6, 1.6, 1.6], in: area)
    #expect(few.rows == [0..<3] && few.sizes[0] == CGSize(width: 272, height: 170))
    #expect(few.size == CGSize(width: 272 * 3 + 16 * 2 + 48, height: 170 + 36 + 48))
    // 아주 길쭉한 창도 카드 하나가 줄을 다 차지하지 않는다.
    #expect(SwitcherLayout(aspects: [10, 0.1], in: area).sizes.map(\.width) == [408, 153])
    for count in [0, 1, 7, 20, 40] {
        let many = SwitcherLayout(aspects: Array(repeating: 1.6, count: count), in: area)
        #expect(many.rows.flatMap(Array.init) == Array(0..<count))
        #expect(many.size.width <= area.width && many.size.height <= area.height)
    }
}

@Test func 다시_열_인터넷_창의_주소에는_사이트만_남긴다() {
    #expect(WebAddress.site(of: "https://a:b@login.example.com/reset/TOKEN?code=1#access_token=2") == "https://login.example.com/")
    #expect(WebAddress.site(of: "https://example.com:8443/x") == "https://example.com:8443/")
    for text in ["", "about:blank", "data:text/html,x", "http://127.0.0.1:5000/?code=1"] { #expect(WebAddress.site(of: text) == "") }
}

@Test func 전체_화면_창이_둘이어도_순서에_같은_창이_두_번_나오지_않는다() {
    func ids(_ numbers: [Int], _ known: [Int: String], _ games: [String], _ covering: [Int]) -> [String] {
        WindowOrder.match(numbers, known: known, games: games, covering: covering).map { "\($0.id)\($0.number)" }
    }
    // 둘 다 짝을 알 때: 예전에는 앞 창에 A를 덮어써 A가 두 번 나왔다.
    #expect(ids([20, 10, 5], [10: "A", 20: "B", 5: "s"], ["A", "B"], [20, 10]) == ["B20", "A10", "s5"])
    // 뒤의 것만 알 때는 남은 게임을 앞에, 아무것도 모를 때는 첫 게임을 앞에 잇는다.
    #expect(ids([20, 10], [10: "A"], ["A", "B"], [20, 10]) == ["B20", "A10"])
    #expect(ids([20, 10], [:], ["A", "B"], [20, 10]) == ["A20"])
    // 게임은 하나인데 화면을 채운 창이 둘일 때
    #expect(ids([20, 10], [10: "A"], ["A"], [20, 10]) == ["A20"])
    #expect(ids([10, 5], [10: "A", 5: "s"], [], []) == ["A10", "s5"])
}
