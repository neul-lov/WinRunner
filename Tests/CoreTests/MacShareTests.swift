import Foundation
import Testing
@testable import Core

private func mark(_ url: URL) -> Bool { getxattr(url.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) > 0 }
private func write(_ text: String, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

@Test func 맥에서_복사한_파일만_보틀_안에_복사해_넘긴다() throws {
    let fm = FileManager.default, bottle = try makeBottle(), mac = fm.temporaryDirectory.appending(path: UUID().uuidString).resolvingSymlinksInPath()
    defer { try? fm.removeItem(at: bottle.directory); try? fm.removeItem(at: mac) }
    let files = BottleFiles(bottle: bottle), share = MacShare(files: files, home: mac), box = files.drive.appending(path: "winrunner/clipboard")
    for name in ["가?.txt", "폴더/안/b.txt", ".ssh/id", "폴더/.숨김/c", "Library/d", "Library2/e"] { try write(name, mac.appending(path: name)) }

    #expect(share.handOver([mac.appending(path: "가?.txt"), mac.appending(path: "폴더")], number: 7) == .ready)
    #expect(try String(contentsOf: box.appending(path: "7/0/가_.txt"), encoding: .utf8) == "가?.txt")
    #expect(fm.fileExists(atPath: box.path + "/7/1/폴더/안/b.txt") && !fm.fileExists(atPath: box.path + "/7.new"))
    // 맥을 다시 켜면 번호가 겹친다. 새로 복사한 것만 남아야 한다.
    #expect(share.handOver([mac.appending(path: "Library2/e")], number: 7) == .ready)
    #expect(try fm.subpathsOfDirectory(atPath: box.path + "/7").sorted() == ["0", "0/e"])

    for name in [".ssh/id", ".ssh", "폴더/.숨김/c", "Library/d", "Library", ""] { #expect(share.handOver([mac.appending(path: name)], number: 8) == .hidden) }
    if case .failed = share.handOver([mac.appending(path: "없음")], number: 9) {} else { Issue.record("없는 파일") }
    #expect(try fm.contentsOfDirectory(atPath: box.path) == ["7"])

    try write("x", box.appending(path: "8/0/x")); try write("x", box.appending(path: "남의 것/x"))
    share.tidy(keeping: 9)
    #expect(try fm.contentsOfDirectory(atPath: box.path).count == 3) // 한 시간이 지나지 않았다.
    share.tidy(keeping: 7, now: Date() + 4000)
    #expect(try Set(fm.contentsOfDirectory(atPath: box.path)) == ["7", "남의 것"])
}

@Test func 넘기는_자리를_링크로_바꿔_놓으면_쓰지도_지우지도_않는다() throws {
    let fm = FileManager.default, bottle = try makeBottle(), mac = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: bottle.directory); try? fm.removeItem(at: mac) }
    let files = BottleFiles(bottle: bottle), share = MacShare(files: files, home: mac.appending(path: "home"))
    try write("소중함", mac.appending(path: "12/0/a")); try write("b", mac.appending(path: "b"))
    try fm.createDirectory(at: files.drive.appending(path: "winrunner"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: files.drive.appending(path: "winrunner/clipboard"), withDestinationURL: mac)
    if case .failed = share.handOver([mac.appending(path: "b")], number: 12) {} else { Issue.record("링크를 따라갔다") }
    share.tidy(keeping: 1, now: Date() + 9999)
    #expect(try String(contentsOf: mac.appending(path: "12/0/a"), encoding: .utf8) == "소중함")
    #expect(MacShare.isFromWindows(types: ["public.file-url", "org.winehq.builtin.hdrop"]) && !MacShare.isFromWindows(types: ["public.file-url"]))
}

@Test func 공유_폴더는_맥에_있어_윈도우를_지워도_남는다() throws {
    let fm = FileManager.default, bottle = try makeBottle(), mac = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: bottle.directory); try? fm.removeItem(at: mac) }
    try fm.createDirectory(at: mac, withIntermediateDirectories: true)
    let real = mac.appending(path: "윈도우와 공유", directoryHint: .isDirectory)
    let files = BottleFiles(bottle: bottle, shared: real), share = MacShare(files: files), folder = share.sharedFolder
    func links() -> [String] { Isolation.outsideLinks(in: bottle.prefix, shared: real) }
    try share.prepareSharedFolder(); try share.prepareSharedFolder()
    try write("맥에서", real.appending(path: "a.txt"))
    try Isolation.disconnect(prefix: bottle.prefix, shared: real)
    #expect(links().isEmpty && files.contains(folder))
    let shown = try files.list(files.userFolder("Desktop"))
    #expect(shown.map(\.name) == [MacShare.folderName] && shown[0].isFolder)
    #expect(try files.list(folder).map(\.name) == ["a.txt"])
    #expect(files.windowsPath(folder.appending(path: "a.txt")).hasSuffix("\\Desktop\\맥과 공유\\a.txt"))
    // 탐색기에서 안의 것은 바꾸고, 폴더 자체는 못 바꾼다.
    try files.rename(folder.appending(path: "a.txt"), to: "b.txt")
    try files.create(folder: true, named: "안", in: folder)
    try files.paste([folder.appending(path: "b.txt")], into: folder.appending(path: "안"), moving: true)
    #expect(fm.fileExists(atPath: real.path + "/안/b.txt"))
    try files.paste([folder], into: files.drive, moving: false)
    #expect((try? fm.destinationOfSymbolicLink(atPath: files.drive.path + "/" + MacShare.folderName)) == nil && fm.fileExists(atPath: files.drive.path + "/맥과 공유/안/b.txt"))
    #expect(throws: (any Error).self) { try files.trash(folder) }
    #expect(throws: (any Error).self) { try files.rename(folder, to: "다른 이름") }

    // 같은 이름으로 다른 곳을 가리키는 링크와, 다른 이름으로 공유 폴더를 가리키는 링크는 끊는다.
    let users = files.userFolder("Desktop").deletingLastPathComponent()
    try fm.createSymbolicLink(at: users.appending(path: "Documents"), withDestinationURL: mac)
    try fm.removeItem(atPath: users.path + "/Desktop/" + MacShare.folderName)
    try fm.createSymbolicLink(atPath: users.path + "/Desktop/" + MacShare.folderName, withDestinationPath: mac.path)
    #expect(links().count == 2 && !files.contains(folder))
    try Isolation.disconnect(prefix: bottle.prefix, shared: real)
    try share.prepareSharedFolder() // 끊으며 생긴 빈 폴더 자리에 다시 잇는다.
    #expect(links().isEmpty && fm.fileExists(atPath: folder.path + "/안/b.txt"))

    try fm.removeItem(at: bottle.directory)
    #expect(try String(contentsOf: real.appending(path: "안/b.txt"), encoding: .utf8) == "맥에서")
}

@Test func 격리는_공유_폴더_하나만_열고_링크로_바꿔치기하지_못한다() throws {
    let fm = FileManager.default, root = fm.temporaryDirectory.appending(path: UUID().uuidString), home = root.appending(path: "home"), shared = home.appending(path: "윈도우와 공유")
    defer { try? fm.removeItem(at: root) }
    try write("비밀", home.appending(path: "비밀.txt")); try write("a", shared.appending(path: "a.txt"))
    func profile() -> String { Isolation.sandboxProfile(prefix: root.appending(path: "prefix"), engine: root.appending(path: "engine"), home: home.path, shared: shared) }
    let rules = profile()
    func run(_ command: String) throws -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
        process.arguments = ["-p", rules, "/bin/sh", "-c", "cd / && S=\"$0/윈도우와 공유\" && " + command, home.path]
        (process.standardInput, process.standardOutput, process.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        try process.run(); process.waitUntilExit()
        return process.terminationStatus == 0
    }
    #expect(try run(#"cat "$S/a.txt" && echo b > "$S/b.txt" && mkdir "$S/c" && mv "$S/b.txt" "$S/c/" && rm -r "$S/c""#))
    #expect(try !run(#"cat "$0/비밀.txt""#))
    #expect(try !run(#"echo x > "$0/새것""#))
    #expect(try !run(#"mv "$S" "$0/옮김""#))
    #expect(try !run(#"mv "$S" "$S/안""#))
    #expect(try run(#"ln -s "$0" "$S/링크""#) && !run(#"cat "$S/링크/비밀.txt""#)) // 링크는 만들어도 따라가지 못한다.
    #expect(try !run(#"rm -rf "$S"; ln -s "$0" "$S" && cat "$S/비밀.txt""#))
    try write("a", shared.appending(path: "a.txt")) // 위의 rm이 안의 것은 지운다.
    // 하드 링크로 밖의 파일에 안의 이름을 붙이지 못한다. 안에서 안으로 거는 것은 된다.
    #expect(try !run(#"ln "$0/비밀.txt" "$S/x""#))
    #expect(try !run(#"cat "$S/x""#) && run(#"ln "$S/a.txt" "$S/y" && cat "$S/y""#))
    // 받은 파일 표시는 달지도, 바꾸지도, 떼지도 못한다. 다른 속성은 쓴다.
    try write("m", shared.appending(path: "m.command"))
    #expect(setxattr(shared.path + "/m.command", "com.apple.quarantine", "0083;0;a;", 9, 0, 0) == 0)
    #expect(try !run(#"xattr -w com.apple.quarantine "00c3;0;a;" "$S/a.txt""#) && !mark(shared.appending(path: "a.txt")))
    #expect(try !run(#"xattr -w com.apple.quarantine "00c3;0;a;" "$S/m.command""#))
    #expect(try !run(#"xattr -d com.apple.quarantine "$S/m.command""#) && mark(shared.appending(path: "m.command")))
    #expect(try run(#"xattr -w user.DOSATTRIB 1 "$S/m.command""#))
    var info = stat()
    #expect(lstat(shared.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR)
    // 맥 쪽에서 링크로 바뀌어 있으면 아무것도 열지 않는다.
    try fm.removeItem(at: shared); try fm.createSymbolicLink(at: shared, withDestinationURL: home)
    #expect(!profile().contains("윈도우와 공유") && MacShare.realPath(of: shared) == nil)
}

@Test func 맥으로_나가는_파일에_받은_파일_표시를_한다() async throws {
    let fm = FileManager.default, bottle = try makeBottle(), mac = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: bottle.directory); try? fm.removeItem(at: mac) }
    let files = BottleFiles(bottle: bottle, shared: mac.appending(path: "공유")), share = MacShare(files: files)
    try fm.createDirectory(at: mac, withIntermediateDirectories: true)
    let folder = try share.prepareSharedFolder()
    let mine = mac.appending(path: "mine.command"), hidden = files.drive.appending(path: "evil.command")
    try write("x", mine); try write("x", hidden)
    let old = folder.appending(path: "전부터.app/Contents/MacOS/a"); try write("x", old)
    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: old.path)
    try fm.createSymbolicLink(at: folder.appending(path: "링크"), withDestinationURL: hidden)
    try fm.createSymbolicLink(at: folder.appending(path: "밖"), withDestinationURL: mine)

    let watch = MacShare.Watch(share)
    let new = folder.appending(path: "하위/새것.command")
    try await Task.sleep(for: .milliseconds(300))
    try write("x", new)
    for _ in 0..<50 where !(mark(new) && mark(old) && mark(hidden)) { try await Task.sleep(for: .milliseconds(100)) }
    #expect(watch != nil && mark(new) && mark(old) && mark(hidden) && mark(folder.appending(path: "전부터.app")))
    #expect(try fm.attributesOfItem(atPath: old.path)[.posixPermissions] as? Int == 0o555)
    #expect(!mark(mine)) // 사용자의 파일은 건드리지 않는다.
    share.quarantine([mine])
    #expect(!mark(mine))
}
