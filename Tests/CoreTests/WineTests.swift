import Foundation
import Testing
@testable import Core

private let real = Workspace.standard()

/// 진짜 Wine으로 확인한다. 엔진이 없는 컴퓨터에서는 건너뛴다.
@Test(.enabled(if: !real.listEngines().isEmpty), .timeLimit(.minutes(3)))
func 진짜_보틀에서_맥_폴더가_닫혀_있다() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appending(path: "winrunner-test-\(UUID().uuidString)")
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let ws = Workspace(root: root)
    let bottle = try ws.createBottle(name: "시험", engine: #require(real.listEngines().first))
    let runner = WineRunner(workspace: ws, bottle: bottle, engine: try #require(real.listEngines().first))
    defer { try? runner.forceStop() }
    #expect(Isolation.outsideLinks(in: bottle.prefix).isEmpty)

    // 굴림이 맥 글꼴에 연결돼 있어야 메뉴의 한글이 네모로 나오지 않는다.
    let registry = try String(contentsOf: bottle.prefix.appending(path: "user.reg"), encoding: .utf8)
    #expect(registry.contains("\"Gulim\"=\"Apple SD Gothic Neo\""))

    // 홈 폴더의 파일로 가는 링크를 일부러 만들어, 샌드박스가 링크를 따라가는 것까지 막는지 본다.
    let secret = URL(filePath: NSHomeDirectory()).appending(path: ".winrunner-test-\(UUID().uuidString)")
    try Data("SECRET".utf8).write(to: secret)
    defer { try? fm.removeItem(at: secret) }
    let drive = bottle.prefix.path + "/drive_c"
    try Data("INSIDE".utf8).write(to: URL(filePath: drive + "/inside.txt"))
    try fm.createSymbolicLink(atPath: drive + "/leak.txt", withDestinationPath: secret.path)

    func type(_ path: String, with runner: WineRunner) async throws -> String {
        await withCheckedContinuation { done in
            do {
                try runner.start("cmd.exe", arguments: ["/c", "type", path]) { _, _ in done.resume() }
            } catch {
                Issue.record(error)
                done.resume()
            }
        }
        return ws.readLog(try #require(ws.logFiles(for: bottle).first))
    }
    #expect(try await type("C:\\inside.txt", with: runner).contains("INSIDE"))
    #expect(try await !type("C:\\leak.txt", with: runner).contains("SECRET"))

    // 홈 폴더 밖(여기서는 맥의 임시 폴더)에도 쓰지 못해야 한다.
    let outside = fm.temporaryDirectory.appending(path: "winrunner-outside-\(UUID().uuidString)")
    try fm.createDirectory(at: outside, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: outside) }
    try fm.createSymbolicLink(atPath: drive + "/outside", withDestinationPath: outside.path)
    func write(_ path: String, with runner: WineRunner) async {
        await withCheckedContinuation { done in
            do { try runner.start("cmd.exe", arguments: ["/c", "echo x>" + path]) { _, _ in done.resume() } } catch {
                Issue.record(error)
                done.resume()
            }
        }
    }
    await write("C:\\written.txt", with: runner)
    #expect(fm.fileExists(atPath: drive + "/written.txt"))
    await write("C:\\outside\\a.txt", with: runner)
    #expect(try fm.contentsOfDirectory(atPath: outside.path).isEmpty)

    // 실행한 뒤에도 USB 디스크나 z:가 다시 붙지 않아야 한다.
    #expect(try fm.contentsOfDirectory(atPath: bottle.prefix.path + "/dosdevices").filter { $0.contains("::") || $0 == "z:" || $0 == "d:" } == [])
    #expect(Isolation.outsideLinks(in: bottle.prefix).isEmpty)
    #expect(runner.isActive())
    try runner.forceStop()
    #expect(!runner.isActive())

    // 비교: 연결을 켠 설정에서는 같은 링크로 읽힌다. 위의 시험이 다른 이유로 통과한 것이 아님을 확인한다.
    var open = bottle.config
    open.macFolderAccess = true
    let openRunner = WineRunner(workspace: ws, bottle: Bottle(config: open, directory: bottle.directory),
                                engine: runner.engine)
    #expect(try await type("C:\\leak.txt", with: openRunner).contains("SECRET"))
    await write("C:\\outside\\b.txt", with: openRunner)
    #expect(try fm.contentsOfDirectory(atPath: outside.path) == ["b.txt"])
}
