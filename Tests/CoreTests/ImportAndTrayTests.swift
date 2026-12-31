import Foundation
import Testing
@testable import Core

@Test func 맥_파일은_하나가_안_되어도_나머지를_복사한다() throws {
    let fm = FileManager.default
    let bottle = try makeBottle(), mac = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: bottle.directory); try? fm.removeItem(at: mac) }
    let files = BottleFiles(bottle: bottle), target = files.drive.appending(path: "games")
    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    try fm.createDirectory(at: mac.appending(path: "폴더/안쪽"), withIntermediateDirectories: true)
    let names = ["보통.txt", "뭐지?.txt", "뭐지_.txt", "a:b.txt", "끝점.", "con.txt", "잠김.txt", "폴더/왜?.txt", "폴더/안쪽/별*.txt", "폴더/잠김.txt", "폴더/보통.txt"]
    for name in names { try Data(name.utf8).write(to: mac.appending(path: name)) }
    for name in ["잠김.txt", "폴더/잠김.txt"] { try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: mac.appending(path: name).path) }
    let before = try fm.subpathsOfDirectory(atPath: mac.path).sorted()

    let picked = ["뭐지?.txt", "잠김.txt", "보통.txt", "뭐지_.txt", "a:b.txt", "끝점.", "con.txt", "폴더", "없는 파일"].map { mac.appending(path: $0) }
    let report = try files.importFromMac(picked, into: target)
    #expect(report.copied == 7)
    #expect(Set(report.renamed.map(\.from)) == ["뭐지?.txt", "a/b.txt", "끝점.", "con.txt", "별*.txt", "왜?.txt"])
    #expect(report.skipped.map(\.name).sorted() == ["없는 파일", "잠김.txt", "잠김.txt"].sorted())
    let after = Set(try fm.subpathsOfDirectory(atPath: target.path))
    #expect(after == ["보통.txt", "뭐지_.txt", "뭐지_ (2).txt", "a_b.txt", "끝점", "_con.txt", "폴더", "폴더/왜_.txt", "폴더/보통.txt", "폴더/안쪽", "폴더/안쪽/별_.txt"])
    #expect(try String(contentsOf: target.appending(path: "뭐지_ (2).txt"), encoding: .utf8) == "뭐지_.txt")
    #expect(try fm.subpathsOfDirectory(atPath: mac.path).sorted() == before) // 원본은 그대로다.
    #expect(report.message.contains("뭐지?.txt → 뭐지_.txt") && report.message.contains("외 3개") && report.message.contains("잠김.txt(읽을 권한이 없음)"))
    #expect(throws: (any Error).self) { try files.importFromMac(picked, into: mac) }
}

@Test func 윈도우가_못_쓰는_이름만_바꾼다() {
    for name in ["보통 이름.txt", "👨‍👩‍👧.png", ".gitignore", "console.txt", "com10.txt", "a.b.c", "한글 (2).zip"] { #expect(BottleFiles.windowsName(name) == name) }
    #expect(BottleFiles.windowsName("<a>|\"b\"\\.txt") == "_a___b__.txt")
    #expect(BottleFiles.windowsName("줄\n바꿈\t.txt") == "줄_바꿈_.txt")
    #expect(BottleFiles.windowsName("끝. . ") == "끝" && BottleFiles.windowsName("...") == "_")
    #expect(BottleFiles.windowsName("COM1.log") == "_COM1.log" && BottleFiles.windowsName("nul") == "_nul" && BottleFiles.windowsName("lpt².txt") == "_lpt².txt")
}

@Test func 도우미가_알린_트레이를_읽는다() {
    var parser = HelperParser()
    let bytes = Data("T\t655\t3\t32768\t4\tC:\\Talk\\Talk.exe\t메신저 - 새 글 2개\nT\t656\t4294967295\t1024\t0\tC:\\a\\Launcher.exe\t \nTEND\nJ\t655\t3\t1\t00ff10a0\nEND\n".utf8)
    for cut in 1..<bytes.count {
        let messages = parser.feed(bytes.prefix(cut)) + parser.feed(bytes.dropFirst(cut))
        guard messages.count == 3, case .tray(let icons) = messages[0], case .trayImage(let id, let image) = messages[1] else { Issue.record("\(cut)"); return }
        #expect(icons.map(\.name) == ["메신저 - 새 글 2개", "launcher.exe"] && icons[0].id == id && icons[1].id == .init(window: 656, icon: .max))
        #expect(image.side == 1 && messages[2] == .windows([]))
    }
    #expect(parser.feed(Data("TEND\n".utf8)) == [.tray([])])
    #expect(BottleHelper.Command.tray(.init(window: 655, icon: 3), right: true, clicks: 1, CGPoint(x: 10.6, y: 20)).line == "tray 655 3 1 1 10 20\n")
    #expect(TrayIcon(line: "T\t655\t3\t32768\t4\tC:\\a.exe\t이름 하나").map { BottleHelper.Command.adopt($0).line } == "trayadd 655 3 32768 4 이름 하나\n")
}

@Test func 입력_언어를_한_글자로_보인다() {
    #expect(["ko", "ko-KR", "en", "en-US", "ja", "zh-Hans", "fr"].map(InputLetter.of) == ["한", "한", "A", "A", "あ", "中", "FR"])
    #expect(InputLetter.of(language: nil) == nil && InputLetter.of(language: "") == nil)
}
