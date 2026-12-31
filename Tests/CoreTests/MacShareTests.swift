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

@Test func 공유_폴더는_보틀_안에_만들고_맥에는_링크만_둔다() throws {
    let fm = FileManager.default, bottle = try makeBottle(), other = try makeBottle(), mac = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { for url in [bottle.directory, other.directory, mac] { try? fm.removeItem(at: url) } }
    try fm.createDirectory(at: mac, withIntermediateDirectories: true)
    let files = BottleFiles(bottle: bottle), share = MacShare(files: files), link = mac.appending(path: MacShare.linkName)
    let folder = try share.prepareSharedFolder(linkIn: mac)
    try share.prepareSharedFolder(linkIn: mac)
    #expect(files.contains(folder))
    #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == folder.path)
    #expect(Isolation.outsideLinks(in: bottle.prefix).isEmpty) // 윈도우에서 맥으로 열린 길은 없다.
    try write("맥에서", link.appending(path: "a.txt"))
    #expect(try files.list(folder).map(\.name) == ["a.txt"])
    #expect(throws: (any Error).self) { try files.trash(folder) }
    #expect(throws: (any Error).self) { try files.rename(folder, to: "다른 이름") }

    // 이 앱이 만들지 않은 링크와 파일은 그대로 둔다.
    try fm.removeItem(at: link); try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "/usr")
    try share.prepareSharedFolder(linkIn: mac)
    #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == "/usr")
    try fm.removeItem(at: link); try write("내 파일", link)
    try share.prepareSharedFolder(linkIn: mac)
    #expect(try String(contentsOf: link, encoding: .utf8) == "내 파일")
    // 윈도우를 새로 만들었으면 옛 링크를 새 폴더로 돌린다.
    try fm.removeItem(at: link); try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "/x/bottles/bottle-1/prefix/drive_c/users/a/Desktop/맥과 공유")
    try share.prepareSharedFolder(linkIn: mac)
    #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == folder.path)
}

@Test func 맥으로_나가는_파일에_받은_파일_표시를_한다() async throws {
    let fm = FileManager.default, bottle = try makeBottle(), mac = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: bottle.directory); try? fm.removeItem(at: mac) }
    let files = BottleFiles(bottle: bottle), share = MacShare(files: files), folder = try share.prepareSharedFolder(linkIn: nil)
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
