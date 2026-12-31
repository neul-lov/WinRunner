import Foundation
import Testing
@testable import Core

private func process(_ pid: pid_t, _ path: String, title: String? = nil) -> WindowsProcess {
    WindowsProcess(id: .init(pid: pid, start: 1), path: path, title: title ?? path.split(separator: "\\").last.map(String.init)!, is32Bit: false,
                   user: "나", threads: 1, memory: 10, isSuspended: false, cpu: 0.1)
}

private func window(_ id: Int, _ path: String) -> BottleWindow { BottleWindow(line: "W\t\(id)\t0\t0\t0\t10\t10\t\(path)\t제목")! }

@Test func 답이_없는_창을_읽는다() {
    var parser = HelperParser()
    let bytes = Data("H\nH\t65550\t12\nEND\n".utf8)
    for cut in 1..<bytes.count {
        #expect(parser.feed(bytes.prefix(cut)) + parser.feed(bytes.dropFirst(cut)) == [.hung([]), .hung([65550, 12]), .windows([])])
    }
    #expect(BottleHelper.Command.watch(true).line == "watch 1\n" && BottleHelper.Command.watch(false).line == "watch 0\n")
}

@Test func 한_앱의_프로세스를_묶고_멈춘_것을_가린다() throws {
    let steam = "C:\\Program Files (x86)\\Steam\\", game = steam + "steamapps\\common\\Farm\\"
    let all = [process(5, steam + "bin\\cef\\steamwebhelper.exe"), process(9, steam + "steam.exe"), process(3, game + "Farm.exe"), process(4, game + "Crash.exe"),
               process(1, "C:\\windows\\system32\\services.exe"), process(2, "C:\\windows\\system32\\explorer.exe"), process(6, "C:\\a\\a.exe"), process(7, "C:\\a\\a.exe"), process(8, "C:\\b.exe")]
    let windows = [window(30, game + "Farm.exe"), window(60, "C:\\a\\a.exe"), window(70, "C:\\A\\A.exe"), window(20, "C:\\windows\\system32\\explorer.exe")]
    func make(_ hung: Set<Int>, _ owners: [Int: pid_t] = [:]) -> [String: TaskGroup] {
        Dictionary(uniqueKeysWithValues: TaskGroup.make(all, windows: windows, hung: hung, owners: owners, games: [game + "Farm.exe": "팜"]).map { ($0.name, $0) })
    }
    let groups = make([30])
    #expect(Set(groups.keys) == ["Steam", "팜", "services.exe", "explorer.exe", "a.exe", "b.exe"])
    #expect(groups["Steam"]?.processes.map(\.id.pid) == [9, 5]) // steam.exe를 먼저 끝내야 화면 프로그램을 되살리지 않는다.
    #expect(groups["Steam"]?.section == .background && groups["b.exe"]?.section == .background)
    #expect(groups["팜"]?.section == .apps && groups["팜"]?.isHung == true && groups["팜"]?.hung.map(\.pid) == [3])
    #expect(groups["services.exe"]?.section == .system && groups["explorer.exe"]?.section == .system)
    #expect(groups["a.exe"]?.isHung == false && abs((groups["a.exe"]?.cpu ?? 0) - 0.2) < 1e-9)
    // 같은 프로그램이 여럿이면 창의 주인을 알 때만 하나를 짚는다.
    #expect(make([60])["a.exe"]?.isHung == true && make([60])["a.exe"]?.hung.isEmpty == true)
    #expect(make([60], [60: 7])["a.exe"]?.hung.map(\.pid) == [7])
}

@Test func 프로세스_명령에서_경로만_고른다() {
    #expect(Leftovers.path(in: "C:\\Program Files\\A b\\a.exe -x C:\\b.exe") == "C:\\Program Files\\A b\\a.exe")
    #expect(Leftovers.path(in: "\"C:/g/Game.EXE\" -w") == "C:\\g\\Game.EXE")
    #expect(Leftovers.path(in: "/opt/wine/bin/wineserver") == "wineserver")
}

@Test func 실행_파일의_이름과_비트를_읽는다() {
    func number(_ value: Int, _ size: Int) -> Data { Data((0..<size).map { UInt8(value >> (8 * $0) & 0xFF) }) }
    var file = Data("MZ".utf8) + Data(count: 0x3A) + number(0x40, 4)
    file += Data("PE\0\0".utf8) + number(0x14C, 2) + number(1, 2) + Data(count: 12) + number(0, 2) + Data(count: 2)
    let resource = "FileDescription\0\0농장 게임\0".data(using: .utf16LittleEndian)!
    file += Data(".rsrc\0\0\0".utf8) + number(0, 8) + number(resource.count, 4) + number(file.count + 40, 4) + Data(count: 16)
    file += resource
    #expect(ProgramDetails(file)?.title == "농장 게임" && ProgramDetails(file)?.is32Bit == true)
    for length in 0..<file.count { _ = ProgramDetails(file.prefix(length)) } // 잘린 파일에서 죽지 않는다.
    #expect(ProgramDetails(Data("그냥 글".utf8)) == nil)
}

/// 보틀 밖의 프로세스와, 번호만 같고 시작한 때가 다른 프로세스는 끝내지 않는다.
@Test func 이_보틀의_프로세스만_끝낸다() async throws {
    // 임시 폴더(/var)는 /private/var의 다른 이름이라 프로세스의 경로와 글자가 다르다. 빌드 폴더를 쓴다.
    let fm = FileManager.default, folder = URL(filePath: #filePath).appending(path: "../../../.build/tasks-\(UUID().uuidString)").standardizedFileURL
    let bottle = Bottle(config: BottleConfig(id: "b", name: "b", createdAt: Date(), engineID: "e", engineVersion: "1"), directory: folder.appending(path: "bottle"))
    defer { try? fm.removeItem(at: folder) }
    let bin = folder.appending(path: "bin")
    try fm.createDirectory(at: bin, withIntermediateDirectories: true)
    try fm.createDirectory(at: bottle.prefix, withIntermediateDirectories: true)
    // 맥의 sleep은 옮기면 켜지지 않으므로 직접 만든다.
    let source = folder.appending(path: "s.c"), program = bin.appending(path: "wine")
    try Data("#include <unistd.h>\nint main(void) { sleep(60); return 0; }\n".utf8).write(to: source)
    let compiler = try Process.run(URL(filePath: "/usr/bin/cc"), arguments: ["-o", program.path, source.path])
    compiler.waitUntilExit()
    let engine = Engine(manifest: EngineManifest(id: "e", name: "e", version: "1", cpuMode: .rosetta, supports32Bit: true, directXVersions: [], winePath: "bin/wine", wineserverPath: "bin/wineserver"), directory: folder)
    let monitor = TaskMonitor(runner: WineRunner(workspace: Workspace(root: folder), bottle: bottle, engine: engine))
    func start(in place: URL) throws -> Process {
        let p = Process()
        p.executableURL = program
        p.currentDirectoryURL = place
        try p.run()
        return p
    }
    let mine = try start(in: bottle.prefix), other = try start(in: folder)
    defer { mine.terminate(); other.terminate() }
    try await Task.sleep(for: .milliseconds(300))
    let found = await monitor.sample().processes
    #expect(found.map(\.id.pid) == [mine.processIdentifier])
    let id = try #require(found.first).id
    #expect(await monitor.end([.init(pid: id.pid, start: id.start + 1), .init(pid: other.processIdentifier, start: 0)]).isEmpty)
    #expect(mine.isRunning && other.isRunning)
    kill(mine.processIdentifier, SIGSTOP) // 멈춰 있어도 끝난다.
    #expect(await monitor.sample().processes.first?.isSuspended == true)
    #expect(await monitor.end([id]).isEmpty)
    mine.waitUntilExit()
    #expect(!mine.isRunning && other.isRunning)
}

@Test func 이름뿐인_프로세스를_창의_경로로_잇는다() {
    let processes = [process(1, "Game.exe"), process(2, "two.exe"), process(3, "C:\\a\\full.exe"), process(4, "wineserver")]
    let windows = [window(1, "C:\\Games\\game.exe"), window(2, "C:\\a\\two.exe"), window(3, "C:\\b\\two.exe"), window(4, "C:\\z\\full.exe")]
    #expect(TaskGroup.settle(processes, windows: windows).map(\.path) == ["C:\\Games\\game.exe", "two.exe", "C:\\a\\full.exe", "wineserver"])
    #expect(["C:\\a b\\x.exe", "d:\\x.exe"].allSatisfy(Leftovers.isFull))
    #expect(!["x.exe", ".\\x.exe", "C:x.exe", "C:\\PROGRA~1\\x.exe", "C:\\a\\..\\x.exe", "wine"].contains(where: Leftovers.isFull))
}
