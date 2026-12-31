import Foundation
import Testing
@testable import Core

private var fm: FileManager { .default }

/// 시험마다 새 임시 작업 폴더를 쓰고 끝나면 지운다.
private func withWorkspace(_ body: (Workspace) throws -> Void) throws {
    let root = fm.temporaryDirectory.appending(path: "winrunner-test-\(UUID().uuidString)")
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    try body(Workspace(root: root))
}

private func manifest(wine: String = "bin/wine") -> EngineManifest {
    EngineManifest(id: "e1", name: "Test", version: "1.0", cpuMode: .rosetta, supports32Bit: true,
                   directXVersions: [11], winePath: wine, wineserverPath: "bin/wineserver")
}

@discardableResult
private func installFakeEngine(_ ws: Workspace, manifest m: EngineManifest = manifest()) throws -> URL {
    let dir = ws.engines.appending(path: m.id)
    try fm.createDirectory(at: dir.appending(path: "bin"), withIntermediateDirectories: true)
    for tool in ["wine", "wineserver"] {
        fm.createFile(atPath: dir.appending(path: "bin/\(tool)").path, contents: Data("#!/bin/sh\nexit 1\n".utf8),
                      attributes: [.posixPermissions: 0o755])
    }
    try JSONFile.write(m, to: dir.appending(path: "manifest.json"))
    return dir
}

private func addBottle(_ ws: Workspace, id: String = "bottle-1") throws -> Bottle {
    let config = BottleConfig(id: id, name: "시험", createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                              engineID: "e1", engineVersion: "1.0")
    let bottle = Bottle(config: config, directory: ws.bottles.appending(path: id))
    try fm.createDirectory(at: bottle.prefix, withIntermediateDirectories: true)
    try JSONFile.write(config, to: bottle.directory.appending(path: "bottle.json"))
    return bottle
}

@Test func 엔진_정보를_쓰고_읽는다() throws {
    try withWorkspace { ws in
        try installFakeEngine(ws)
        #expect(ws.listEngines().map(\.manifest) == [manifest()])
    }
}

@Test func 엔진_폴더_밖의_실행_파일은_거부한다() throws {
    try withWorkspace { ws in
        let dir = try installFakeEngine(ws, manifest: manifest(wine: "../../bin/sh"))
        #expect(throws: RunnerError.self) { try ws.loadEngine(at: dir) }
        #expect(ws.listEngines().isEmpty)
    }
}

@Test func 게임용_엔진이_먼저_오고_보틀의_엔진을_바꾼다() throws {
    try withWorkspace { ws in
        var plain = manifest()
        plain.id = "a0"
        plain.directXVersions = []
        try installFakeEngine(ws, manifest: plain)
        try installFakeEngine(ws)
        #expect(ws.listEngines().map(\.id) == ["e1", "a0"])
        #expect(ws.listEngines().map(\.title) == ["게임용 (DirectX 11)", "기본 (Wine 1.0)"])

        let bottle = try addBottle(ws)
        try ws.setEngine(ws.engine(id: "a0"), for: bottle)
        let changed = try ws.bottle(id: bottle.id)
        #expect(changed.config.engineID == "a0")
        #expect(changed.name == bottle.name && changed.config.createdAt == bottle.config.createdAt)
    }
}

@Test func 보틀_설정을_쓰고_읽는다() throws {
    try withWorkspace { ws in
        let bottle = try addBottle(ws)
        #expect(ws.listBottles().map(\.config) == [bottle.config])
        #expect(!bottle.config.macFolderAccess)
    }
}

@Test func 모르는_설정_형식은_읽지_않는다() throws {
    try withWorkspace { ws in
        let bottle = try addBottle(ws)
        var config = bottle.config
        config.formatVersion = 2
        let file = bottle.directory.appending(path: "bottle.json")
        try JSONFile.write(config, to: file)
        #expect(throws: RunnerError.unsupportedFormat(2)) { try JSONFile.read(BottleConfig.self, from: file) }
    }
}

@Test func 만들기에_실패하면_찌꺼기를_남기지_않는다() throws {
    try withWorkspace { ws in
        try installFakeEngine(ws)
        let engine = try ws.engine(id: "e1")
        #expect(throws: RunnerError.self) { try ws.createBottle(name: "실패", engine: engine) }
        #expect(throws: RunnerError.emptyName) { try ws.createBottle(name: "  ", engine: engine) }
        #expect(try fm.contentsOfDirectory(atPath: ws.bottles.path).isEmpty)
    }
}

@Test func 보틀_폴더_밖은_삭제하지_않는다() throws {
    try withWorkspace { ws in
        let bottle = try addBottle(ws)
        let elsewhere = ws.root.appending(path: "other")
        try fm.copyItem(at: bottle.directory, to: elsewhere)
        #expect(throws: RunnerError.outsideBottles) {
            try ws.deleteBottle(Bottle(config: bottle.config, directory: elsewhere))
        }
        #expect(fm.fileExists(atPath: elsewhere.path))
    }
}

@Test func 밖으로_나가는_링크만_끊고_원본은_그대로_둔다() throws {
    try withWorkspace { ws in
        let prefix = try addBottle(ws).prefix
        let mac = ws.root.appending(path: "Documents")
        try fm.createDirectory(at: mac, withIntermediateDirectories: true)
        let original = mac.appending(path: "중요.txt")
        try Data("원본".utf8).write(to: original)

        let user = prefix.appending(path: "drive_c/users/me")
        let dos = prefix.appending(path: "dosdevices")
        try fm.createDirectory(at: user, withIntermediateDirectories: true)
        try fm.createDirectory(at: dos, withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: user.path + "/Documents", withDestinationPath: mac.path)
        try fm.createSymbolicLink(atPath: dos.path + "/c:", withDestinationPath: "../drive_c")
        try fm.createSymbolicLink(atPath: dos.path + "/z:", withDestinationPath: "/")
        #expect(Isolation.outsideLinks(in: prefix) == ["dosdevices/z:", "drive_c/users/me/Documents"])

        try Isolation.disconnect(prefix: prefix)
        #expect(Isolation.outsideLinks(in: prefix).isEmpty)
        #expect(try fm.contentsOfDirectory(atPath: dos.path) == ["c:"])
        #expect(try fm.contentsOfDirectory(atPath: user.path + "/Documents").isEmpty)
        #expect(try String(contentsOf: original, encoding: .utf8) == "원본")
    }
}

@Test func 유니티_게임이_찾는_글꼴을_연결하고_있던_파일은_두고_격리해도_남는다() throws {
    try withWorkspace { ws in
        let prefix = ws.root.appending(path: "prefix"), fonts = prefix.appending(path: "drive_c/windows/Fonts")
        KoreanFonts.linkFiles(prefix: prefix)
        #expect(!fm.fileExists(atPath: prefix.path))
        try fm.createDirectory(at: fonts, withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: fonts.appending(path: "Arial.TTF"))
        KoreanFonts.linkFiles(prefix: prefix)
        KoreanFonts.linkFiles(prefix: prefix)
        try Isolation.disconnect(prefix: prefix)
        #expect(try fm.contentsOfDirectory(atPath: fonts.path).sorted() == ["ARIALUNI.TTF", "Arial.TTF"])
        #expect(try String(contentsOf: fonts.appending(path: "Arial.TTF"), encoding: .utf8) == "mine")
        #expect(fm.fileExists(atPath: fonts.path + "/ARIALUNI.TTF"))
    }
}

@Test func 윈도우_프로그램에_맥_환경_변수를_넘기지_않는다() throws {
    try withWorkspace { ws in
        try installFakeEngine(ws)
        let runner = try WineRunner(workspace: ws, bottle: addBottle(ws))
        let env = runner.environment(base: ["HOME": "/h", "API_KEY": "x", "WINEPREFIX": "/other", "DYLD_X": "y"])
        #expect(env["API_KEY"] == nil && env["DYLD_X"] == nil)
        #expect(env["WINEPREFIX"] == runner.bottle.prefix.path)
    }
}

@Test func 한국어_윈도우_로그도_읽는다() throws {
    try withWorkspace { ws in
        let file = ws.root.appending(path: "a.log")
        // "가" UTF-8, 이어서 "가" CP949
        try Data([0xEA, 0xB0, 0x80, 0x0A, 0xB0, 0xA1, 0x0D, 0x0A]).write(to: file)
        #expect(ws.readLog(file) == "가\n가\n")
    }
}

@Test func 동시에_시작한_프로그램은_로그가_섞이지_않는다() throws {
    try withWorkspace { ws in
        let bottle = try addBottle(ws)
        let files = try (0..<20).map { _ in try ws.newLogFile(for: bottle, program: "a.exe") }
        #expect(Set(files).count == 20)
    }
}

@Test func 스팀_화면_파일을_바꾸고_되돌아가면_다시_바꾼다() throws {
    try withWorkspace { ws in
        let bottle = try addBottle(ws)
        #expect(try !SteamScreen.fix(bottle.prefix)) // 스팀이 없으면 아무 일도 하지 않는다.
        #expect(!SteamScreen.isReady(bottle.prefix))
        let cef = bottle.prefix.appending(path: "drive_c/Program Files (x86)/Steam/bin/cef/cef.win64")
        try fm.createDirectory(at: cef, withIntermediateDirectories: true)
        let file = cef.appending(path: "steamwebhelper.exe")
        for version in [UInt8(1), 2] {
            let original = Data("MZ".utf8) + Data(repeating: version, count: 2_000_000)
            try original.write(to: file)
            #expect(try SteamScreen.fix(bottle.prefix))
            #expect(try !SteamScreen.fix(bottle.prefix))
            #expect(SteamScreen.isReady(bottle.prefix))
            let new = try Data(contentsOf: file), ours = try #require(Data(base64Encoded: HelperBinary.steamWebHelper))
            #expect(new.starts(with: ours) && new.count == original.count)
            #expect(try Data(contentsOf: cef.appending(path: "steamwebhelper_real.exe")) == original)
        }
        // 이 앱의 옛 버전이 넣은 파일은 새것으로 바꾸되 스팀의 원래 파일은 그대로 둔다.
        let real = try Data(contentsOf: cef.appending(path: "steamwebhelper_real.exe"))
        try (Data("MZ old".utf8) + Data(count: 1_999_996)).write(to: file)
        #expect(try SteamScreen.fix(bottle.prefix))
        #expect(try !SteamScreen.fix(bottle.prefix))
        #expect(try Data(contentsOf: cef.appending(path: "steamwebhelper_real.exe")) == real)
    }
}

@Test func 스팀을_켤_때만_파일_검사를_건너뛴다() {
    let flag = ["-noverifyfiles"]
    #expect(SteamScreen.arguments(for: "C:\\Program Files (x86)\\Steam\\Steam.exe", []) == flag)
    #expect(SteamScreen.arguments(for: "start.exe", ["C:\\x\\Steam.lnk"]) == ["C:\\x\\Steam.lnk"] + flag)
    #expect(SteamScreen.arguments(for: "C:\\t\\notsteam.exe", ["a"]) == ["a"])
    #expect(SteamScreen.arguments(for: "notepad.exe", []) == [])
}

@Test func 창_끌기_위치를_숫자_하나로_묶는다() {
    #expect(ModeSignal.state(window: 7, CGPoint(x: 300, y: -2)) == 7 << 32 | 300 << 16 | 0xFFFE)
    #expect(ModeSignal.state(window: 7, nil) == 7 << 32 | 0x8000_8000)
}

@Test func 주소_표시줄의_글을_주소나_검색으로_바꾼다() {
    #expect(WebAddress.url(for: " store.steampowered.com/about ")?.absoluteString == "https://store.steampowered.com/about")
    #expect(WebAddress.url(for: "http://example.com")?.absoluteString == "http://example.com")
    #expect(WebAddress.url(for: "스팀 설치")?.absoluteString.hasPrefix("https://www.google.com/search?q=") == true)
    #expect(WebAddress.url(for: "3.5")?.host() == "www.google.com")
    #expect(WebAddress.url(for: "file:///etc/passwd")?.host() == "www.google.com")
    #expect(WebAddress.url(for: "  ") == nil)
}

@Test func 이_컴퓨터에서_기다리는_프로그램의_주소를_알아본다() {
    for text in ["http://127.0.0.1:50000/a?b=1", "http://localhost:80/", "http://[::1]:9/"] { #expect(WebAddress.isLoopback(URL(string: text)!)) }
    for text in ["https://127.0.0.1:50000/", "http://127.0.0.1/", "http://127.0.0.1.example.com:80/", "http://example.com:80/", "http://192.168.0.1:80/"] {
        #expect(!WebAddress.isLoopback(URL(string: text)!))
    }
}

@Test func 뒤에서_도는_Wine_프로그램은_엔진이_바뀌어도_알리지_않는다() {
    for background in ["C:\\windows\\system32\\services.exe", "C:\\windows\\system32\\explorer.exe /desktop", "wineserver",
                       "C:\\Program Files (x86)\\Common Files\\Steam\\steamservice.exe"] {
        #expect(!Leftovers.isUserProgram(command: background))
    }
    for program in ["C:\\Program Files (x86)\\Steam\\steam.exe", "notepad.exe", "\"C:\\Game One\\Game.EXE\" -w"] {
        #expect(Leftovers.isUserProgram(command: program))
    }
}

@Test func 엔진에_적힌_설정이_실행_환경에_들어간다() throws {
    var m = manifest()
    m.environment = ["WINEMSYNC": "1", "WINEPREFIX": "/etc", "DYLD_INSERT_LIBRARIES": "x"]
    let copy = try JSONDecoder().decode(EngineManifest.self, from: JSONEncoder().encode(m))
    let bottle = Bottle(config: BottleConfig(id: "b", name: "b", createdAt: Date(), engineID: "e1", engineVersion: "1"),
                        directory: URL(filePath: "/tmp/b"))
    let runner = WineRunner(workspace: Workspace(root: URL(filePath: "/tmp")), bottle: bottle,
                            engine: Engine(manifest: copy, directory: URL(filePath: "/tmp/e")))
    let env = runner.environment(base: [:])
    #expect(env["WINEMSYNC"] == "1")
    #expect(env["WINEPREFIX"] == bottle.prefix.path)
    #expect(env["DYLD_INSERT_LIBRARIES"] == nil)
}

@Test func 스팀이_쓰다_만_작은_파일에도_죽지_않는다() throws {
    try withWorkspace { ws in
        let bottle = try addBottle(ws)
        let cef = bottle.prefix.appending(path: "drive_c/Program Files (x86)/Steam/bin/cef/cef.win64")
        try fm.createDirectory(at: cef, withIntermediateDirectories: true)
        let ours = try #require(Data(base64Encoded: HelperBinary.steamWebHelper))
        #expect(ours.count < 4095) // 끝의 4096바이트를 읽으려다 죽던 크기가 있다.
        try (Data("MZ".utf8) + Data(repeating: 1, count: ours.count)).write(to: cef.appending(path: "steamwebhelper.exe"))
        #expect(try SteamScreen.fix(bottle.prefix))
    }
}

@Test func 긴_로그는_뒤쪽_줄만_읽는다() throws {
    try withWorkspace { ws in
        let file = ws.root.appending(path: "a.log")
        try Data((1...1000).map { "줄 \($0)\n" }.joined().utf8).write(to: file)
        #expect(ws.readLog(file, last: 25) == "줄 999\n줄 1000\n")
        #expect(ws.readLog(file, last: 1_000_000) == ws.readLog(file))
        #expect(ws.readLog(ws.root.appending(path: "없음.log")).isEmpty)
    }
}

/// 부를 창이 없을 때까지 맨 앞으로 부르면 쓰던 순서가 되어야 한다.
@Test func 섞인_창을_쓰던_순서로_되돌린다() {
    for wanted in [["a", "b", "c", "d"], ["c", "a", "d", "b"], ["d", "c", "b", "a"]] {
        var current = ["새 창", "b", "d", "a", "c"], raised = 0
        while let next = WindowOrder.nextToRaise(wanted: wanted + ["닫힌 창"], current: current) {
            current.removeAll { $0 == next }
            current.insert(next, at: 0)
            raised += 1
            guard raised <= 4 else { break }
        }
        #expect(current.filter { $0 != "새 창" } == wanted)
    }
    #expect(WindowOrder.nextToRaise(wanted: ["a", "b", "c"], current: ["a", "b", "c"]) == nil)
    // 맨 앞의 것만 밀려났으면 그것 하나만 부른다.
    #expect(WindowOrder.nextToRaise(wanted: ["a", "b", "c"], current: ["b", "a", "c"]) == "a")
}

@Test func 작업_표시줄_순서를_지키고_새_창은_뒤에_붙인다() {
    #expect(WindowOrder.keep([1, 2, 3], [3, 4, 1]) == [1, 3, 4])
    #expect(WindowOrder.keep([], [3, 1]) == [3, 1])
}

@Test func 엔진의_닷넷과_인터넷_화면_부품을_보틀에_넣고_사용자가_설치한_것은_둔다() throws {
    try withWorkspace { ws in
        let data = ws.root.appending(path: "share"), prefix = ws.root.appending(path: "prefix"), windows = prefix.appending(path: "drive_c/windows")
        func put(_ path: String, _ text: String) throws {
            let url = data.appending(path: path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        func read(_ path: String) -> String? { try? String(contentsOf: windows.appending(path: path), encoding: .utf8) }
        try put("mono/wine-mono-11.3.0/a", "1")
        try put("gecko/wine-gecko-2.47.4-x86/a", "32")
        try put("gecko/wine-gecko-2.47.4-x86_64/a", "64")
        #expect(try !SharedRuntimes.install(engine: data, prefix: prefix))
        #expect(!fm.fileExists(atPath: windows.path))
        try fm.createDirectory(at: windows.appending(path: "system32"), withIntermediateDirectories: true)

        #expect(try SharedRuntimes.install(engine: data, prefix: prefix))
        #expect(read("mono/mono-2.0/a") == "1")
        #expect(read("syswow64/gecko/2.47.4/wine_gecko/a") == "32")
        #expect(read("system32/gecko/2.47.4/wine_gecko/a") == "64")
        #expect(try !SharedRuntimes.install(engine: data, prefix: prefix))
        let registry = SharedRuntimes.registry(engine: data, prefix: prefix)
        #expect(registry.contains(#"Software\Wow6432Node\Wine\MSHTML\2.47.4]"#))
        #expect(registry.contains(#""GeckoPath"="C:\\windows\\system32\\gecko\\2.47.4\\wine_gecko\\""#))

        // 엔진 속의 같은 판을 고친 경우
        try put("mono/wine-mono-11.3.0/a", "fixed")
        try put("mono/wine-mono-11.3.0/winrunner-fix", " assembly-load")
        #expect(try SharedRuntimes.install(engine: data, prefix: prefix))
        #expect(read("mono/mono-2.0/a") == "fixed")
        #expect(try !SharedRuntimes.install(engine: data, prefix: prefix))

        // 엔진을 새 판으로 바꾼 경우
        try fm.removeItem(at: data.appending(path: "mono"))
        try put("mono/wine-mono-12.0.0/a", "2")
        #expect(try SharedRuntimes.install(engine: data, prefix: prefix))
        #expect(read("mono/mono-2.0/a") == "2")

        // 사용자가 직접 설치한 경우
        try fm.removeItem(at: windows.appending(path: "mono/winrunner-mono-2.0"))
        try Data("mine".utf8).write(to: windows.appending(path: "mono/mono-2.0/a"))
        #expect(try !SharedRuntimes.install(engine: data, prefix: prefix))
        #expect(read("mono/mono-2.0/a") == "mine")
    }
}

@Test func 바로_꺼진_이유를_로그에서_찾는다() {
    #expect(FailureReason.find(in: #"00f4:err:module:import_dll Library foo.dll (which is needed by L"C:\\a.exe") not found"#)?.contains("foo.dll") == true)
    #expect(FailureReason.find(in: "err:eventlog:ReportEventW L\"Download the .NET runtime:\\n\"")?.contains(".NET 데스크톱 런타임") == true)
    #expect(FailureReason.find(in: "wine: Unhandled page fault on read access to 00000000")?.contains("멈췄습니다") == true)
    #expect(FailureReason.find(in: "msync: up and running.") == nil)
}

@Test func 맥_글꼴_폴더를_보틀에_잇고_엔진이_바뀌면_고친다() throws {
    try withWorkspace { ws in
        let prefix = ws.root.appending(path: "p"), fonts = prefix.appending(path: "drive_c/windows/Fonts")
        KoreanFonts.linkSystemFonts(prefix: prefix, engine: ws.root)
        #expect(!fm.fileExists(atPath: fonts.path))
        try fm.createDirectory(at: fonts, withIntermediateDirectories: true)
        for engine in ["a", "b"] {
            KoreanFonts.linkSystemFonts(prefix: prefix, engine: ws.root.appending(path: engine))
            #expect(try fm.destinationOfSymbolicLink(atPath: fonts.appending(path: "mac").path) == "/System/Library/Fonts")
            #expect(try fm.destinationOfSymbolicLink(atPath: fonts.appending(path: "marlett.ttf").path).hasSuffix("/\(engine)/fonts/marlett.ttf"))
        }
    }
    #expect(MoreFonts.registry.contains(#""Marlett (TrueType)"="C:\\windows\\Fonts\\marlett.ttf""#))
    #expect(MoreFonts.registry.contains(#""Arial (TrueType)"="C:\\windows\\Fonts\\arial.ttf""#))
}

@Test func 격리하면_보틀_밖에는_쓰지_못하고_맥_앱의_설정과_캐시도_읽지_못한다() throws {
    let fm = FileManager.default, id = UUID().uuidString, root = fm.temporaryDirectory.appending(path: "winrunner-test-\(id)")
    let prefix = root.appending(path: "prefix") // 아직 없는 폴더로 규칙을 만들어도 맞아야 한다.
    let profile = Isolation.sandboxProfile(prefix: prefix, engine: root.appending(path: "engine"))
    try fm.createDirectory(at: prefix, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    func succeeds(_ command: String, _ argument: String) throws -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
        process.arguments = ["-p", profile, "/bin/sh", "-c", command, argument]
        (process.standardInput, process.standardOutput, process.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        try process.run(); process.waitUntilExit()
        return process.terminationStatus == 0
    }
    #expect(try succeeds(#": > "$0""#, prefix.path + "/a"))
    for folder in ["/opt/homebrew", "/opt/homebrew/bin", "/usr/local", "/Applications", "/Library/Fonts", "/Library/Caches", "/Users/Shared",
                   "/private/tmp", "/private/var/tmp", root.path, NSHomeDirectory(), NSHomeDirectory() + "/Library/Preferences"] {
        let file = folder + "/.winrunner-test-" + id
        #expect(try !succeeds(#": > "$0""#, file), "\(folder)")
        try? fm.removeItem(atPath: file)
    }
    #expect(try !succeeds(#"ls "$0""#, NSHomeDirectory() + "/Library/Preferences"))
    #expect(try !succeeds(#"ls "$0""#, NSHomeDirectory() + "/Library/Caches"))
    #expect(try !succeeds(#"defaults read "$0""#, "com.apple.finder"))
    #expect(try !succeeds(#"defaults write "$0" a 1; defaults read "$0" a"#, "winrunner-test-" + id))
}
