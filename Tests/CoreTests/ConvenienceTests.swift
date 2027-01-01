import Foundation
import Testing
@testable import Core

private func drive() throws -> (BottleFiles, URL) {
    let bottle = try makeBottle()
    let downloads = bottle.prefix.appending(path: "drive_c/users/\(NSUserName())/Downloads", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
    let files = BottleFiles(bottle: bottle)
    return (files, files.userFolder("Downloads"))
}

@discardableResult private func tool(_ path: String, _ arguments: [String], in folder: URL) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(filePath: path)
    process.arguments = arguments
    process.currentDirectoryURL = folder
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

/// 압축하지 않은 zip. 이름을 바이트 그대로, UTF-8 표시 없이 넣는다.
private func zip(_ names: [Data]) -> Data {
    func n(_ value: Int, _ size: Int) -> Data { Data((0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }
    var out = Data(), list = Data()
    for name in names {
        let common = n(20, 2) + n(0, 2) + n(0, 2) + n(0, 4) + n(0, 4) + n(0, 4) + n(0, 4) + n(name.count, 2) + n(0, 2)
        list += n(0x0201_4B50, 4) + n(20, 2) + common + n(0, 2) + n(0, 2) + n(0, 2) + n(0, 4) + n(out.count, 4) + name
        out += n(0x0403_4B50, 4) + common + name
    }
    return out + list + n(0x0605_4B50, 4) + n(0, 4) + n(names.count, 2) + n(names.count, 2) + n(list.count, 4) + n(out.count, 4) + n(0, 2)
}

@Test func unpacksIntoOneNewFolder() throws {
    let (files, folder) = try drive(), source = folder.appending(path: "src")
    try FileManager.default.createDirectory(at: source.appending(path: "게임/data"), withIntermediateDirectories: true)
    try Data("a".utf8).write(to: source.appending(path: "게임/data/a.txt"))
    try Data("b".utf8).write(to: source.appending(path: "b.txt"))
    for (name, what) in [("하나.zip", ["게임"]), ("둘.zip", ["게임", "b.txt"]), ("셋.tar.gz", ["b.txt"]), ("넷.7z", ["게임", "b.txt"])] {
        #expect(try tool("/usr/bin/bsdtar", ["-a", "-cf", folder.appending(path: name).path] + what, in: source) == 0)
    }
    // 폴더 하나만 들었으면 그 폴더가, 아니면 압축 파일 이름의 폴더가 생긴다.
    #expect(try Archive.unpack(folder.appending(path: "하나.zip"), in: files).lastPathComponent == "게임")
    #expect(try Archive.unpack(folder.appending(path: "하나.zip"), in: files).lastPathComponent == "게임 (2)")
    let two = try Archive.unpack(folder.appending(path: "둘.zip"), in: files)
    #expect(two.lastPathComponent == "둘")
    #expect(try String(contentsOf: two.appending(path: "게임/data/a.txt"), encoding: .utf8) == "a")
    #expect(try Archive.unpack(folder.appending(path: "셋.tar.gz"), in: files).lastPathComponent == "셋")
    #expect(try Archive.unpack(folder.appending(path: "넷.7z"), in: files).lastPathComponent == "넷")
    #expect(!Archive.opens(URL(filePath: "/a/사진.png")) && !Archive.opens(URL(filePath: "/a/기록.gz")))
}

@Test func readsKoreanZipNames() throws {
    let (files, folder) = try drive(), korean = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
    for (name, encoding) in [("옛날.zip", korean), ("맥.zip", .utf8)] {
        let file = folder.appending(path: name)
        try zip(["설명서.txt", "뷁 저장.txt"].map { $0.data(using: encoding)! }).write(to: file)
        let names = try FileManager.default.contentsOfDirectory(atPath: Archive.unpack(file, in: files).path).map(\.precomposedStringWithCanonicalMapping)
        #expect(Set(names) == ["설명서.txt", "뷁 저장.txt"])
    }
}

@Test func unpackingStaysInsideAndLeavesNothingBehind() throws {
    let (files, folder) = try drive(), source = folder.appending(path: "src"), outside = files.drive.deletingLastPathComponent().appending(path: "outside")
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: source.appending(path: "link"), withDestinationURL: outside)
    try Data("x".utf8).write(to: source.appending(path: "뭐?.txt"))
    try tool("/usr/bin/bsdtar", ["-a", "-cf", folder.appending(path: "링크.tar").path, "link", "뭐?.txt"], in: source)
    let made = try Archive.unpack(folder.appending(path: "링크.tar"), in: files)
    let left = try FileManager.default.contentsOfDirectory(atPath: made.path).map(\.precomposedStringWithCanonicalMapping)
    #expect(left == ["뭐_.txt"])
    // 위로 나가는 이름은 어디에도 쓰지 않는다.
    try zip([Data("../../../../../outside/evil.txt".utf8), Data("ok.txt".utf8)]).write(to: folder.appending(path: "나쁨.zip"))
    _ = try? Archive.unpack(folder.appending(path: "나쁨.zip"), in: files)
    #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path).isEmpty)
    try Data("이것은 압축 파일이 아님".utf8).write(to: folder.appending(path: "가짜.zip"))
    #expect(throws: Archive.Problem.self) { try Archive.unpack(folder.appending(path: "가짜.zip"), in: files) }
    #expect(try !FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix(".winrunner") })
}

@Test func asksForThePassword() throws {
    let (files, folder) = try drive()
    try Data("비밀".utf8).write(to: folder.appending(path: "a.txt"))
    try #require(try tool("/usr/bin/zip", ["-P", "1234", "잠김.zip", "a.txt"], in: folder) == 0)
    let file = folder.appending(path: "잠김.zip")
    #expect(throws: Archive.Problem.needsPassword) { try Archive.unpack(file, in: files) }
    #expect(throws: Archive.Problem.needsPassword) { try Archive.unpack(file, in: files, password: "틀림") }
    // 틀린 암호인데 한 글자짜리 검사를 우연히 통과하는 것
    let lucky = folder.appending(path: "우연.zip")
    try #require(Data(base64Encoded: "UEsDBAoACQAAAJiWIV4yE2ceEgAAAAYAAAAFAAAAYS50eHSKr1e2Y89GWgYPsj7csj7tFVNQSwcIMhNnHhIAAAAGAAAAUEsBAh4DCgAJAAAAmJYhXjITZx4SAAAABgAAAAUAAAAAAAAAAQAAAKSBAAAAAGEudHh0UEsFBgAAAAABAAEAMwAAAEUAAAAAAA==")).write(to: lucky)
    #expect(throws: Archive.Problem.needsPassword) { try Archive.unpack(lucky, in: files, password: "w883") }
    #expect(throws: Never.self) { try Archive.unpack(lucky, in: files, password: "1234") }
    #expect(try String(contentsOf: Archive.unpack(file, in: files, password: "1234").appending(path: "a.txt"), encoding: .utf8) == "비밀")
}

@Test func 풀_수_없는_암호는_다시_묻지_않는다() throws {
    let (files, folder) = try drive()
    // 암호가 걸린 7z(안의 파일), rar 4와 5(목록까지)
    for (name, bytes) in [("가.7z", "N3q8ryccAASQonKZEAAAAAAAAAAuAAAAAAAAAMoIZdgAAAAAAAAAAAAAAAAAAAAAAQQGAAEJEAAHCwEAASQG8QcBAhMADAUACAAABQERDQBhAC4AdAB4AHQAAAAAAA=="),
                          ("나.rar", "UmFyIRoHAM6Zc4AADQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=="),
                          ("다.rar", "UmFyIRoHAQAPOyyeFQQAAAAPAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA")] {
        let file = folder.appending(path: name)
        try #require(Data(base64Encoded: bytes)).write(to: file)
        #expect(throws: Archive.Problem.cannotDecrypt) { try Archive.unpack(file, in: files) }
    }
}

@Test func 압축_풀기를_멈추면_남는_것이_없다() async throws {
    let (files, folder) = try drive(), file = folder.appending(path: "끝없음.tar")
    // 아무도 쓰지 않는 파이프라서 bsdtar가 끝나지 않는다.
    try #require(mkfifo(file.path, 0o600) == 0)
    let task = Task.detached { try Archive.unpack(file, in: files) }
    try await Task.sleep(for: .milliseconds(500))
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    // 저장 공간이 줄어들면 스스로 멈춘다.
    var left: Int64 = 20_000_000_000
    #expect(throws: Archive.Problem.self) { try Archive.unpack(file, in: files, space: { _ in defer { left -= 8_000_000_000 }; return left }) }
    #expect(left < 5_000_000_000)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).map(\.precomposedStringWithCanonicalMapping) == ["끝없음.tar"])
}

@Test func 압축을_풀다_앱을_끝내도_남는_것이_없다() async throws {
    let (files, folder) = try drive(), names = ["가.tar", "나.tar"]
    // 아무도 쓰지 않는 파이프라서 bsdtar가 끝나지 않는다.
    for name in names { try #require(mkfifo(folder.appending(path: name).path, 0o600) == 0) }
    let tasks = names.map { name in Task.detached { try Archive.unpack(folder.appending(path: name), in: files) } }
    try await Task.sleep(for: .milliseconds(500))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 4) // 푸는 중인 숨은 폴더가 둘 있다.
    Archive.stop(tasks)
    let left = try FileManager.default.contentsOfDirectory(atPath: folder.path).map(\.precomposedStringWithCanonicalMapping)
    #expect(left.sorted() == names)
}

@Test func 압축을_푸는_프로그램은_그_파일과_폴더밖에_못_쓴다() throws {
    let (_, home) = try drive(), into = home.appending(path: "푸는 곳"), other = home.appending(path: "다른 곳"), file = home.appending(path: "a.tar")
    for folder in [into, other] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    try Data("비밀".utf8).write(to: home.appending(path: "b.txt"))
    for name in ["a.tar", "c.tar"] { try #require(try tool("/usr/bin/bsdtar", ["-cf", name, "b.txt"], in: home) == 0) }
    let profile = Isolation.unpackProfile(file: file, into: into, home: home.path)
    func run(_ arguments: String...) throws -> Bool { try tool("/usr/bin/sandbox-exec", ["-p", profile] + arguments, in: URL(filePath: "/")) == 0 }
    #expect(try run("/usr/bin/bsdtar", "-xf", file.path, "-C", into.path))
    #expect(try !run("/usr/bin/bsdtar", "-xf", file.path, "-C", other.path))
    #expect(try !run("/usr/bin/bsdtar", "-tf", home.appending(path: "c.tar").path))
    #expect(try !run("/bin/echo"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: other.path).isEmpty)
}

@Test func findsFilesByName() throws {
    let (files, folder) = try drive(), hidden = files.drive.appending(path: "users/\(NSUserName())/AppData/Local")
    try FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: true)
    for url in [folder.appending(path: "내 성적표.xlsx"), folder.appending(path: "성적.txt"), folder.appending(path: "사진.png"), hidden.appending(path: "성적.log")] { try Data().write(to: url) }
    #expect(files.find("성적", limit: 10).map { $0.name.precomposedStringWithCanonicalMapping } == ["성적.txt", "내 성적표.xlsx"])
    #expect(BottleProgram.builtIn.filter { $0.matches("notepad") }.map(\.name) == ["메모장"])
}

@Test func startSearchAlwaysOffersTheWeb() {
    #expect(WebAddress.search(for: "setup.exe")?.host() == "www.google.com")
    #expect(WebAddress.search(for: "한글 & x")?.query()?.contains("%26") == true)
    #expect(WebAddress.url(for: "example.com")?.host() == "example.com")
}

@Test func previewPanelsAreSmallerThanTheSwitcher() {
    let area = CGSize(width: 1400, height: 500), big = SwitcherLayout(aspects: [1.5, 1.5], in: area)
    let small = SwitcherLayout(aspects: [1.5, 1.5], in: area, height: 120, padding: 12)
    #expect(small.size.height < big.size.height)
    #expect(small.sizes.allSatisfy { $0.height == 120 })
    // 창이 많으면 줄을 나누고, 그래도 넘치면 줄인다.
    let many = SwitcherLayout(aspects: Array(repeating: 1.6, count: 30), in: area, height: 120, padding: 12)
    #expect(many.size.height <= area.height && many.size.width <= area.width)
}

@Test func documentsAreToldFromPrograms() {
    func start(_ name: String) -> Bool { BottleProgram(name: name, kind: .installed, command: "start.exe", arguments: []).isDocument }
    #expect(start("clip.mkv") && start("책.v2.hwp"))
    #expect(!start("setup.exe") && !start("SETUP.MSI") && !start("이름만") && !start("."))
    #expect(!BottleProgram(name: "a.mkv", kind: .installed, command: "a.exe", arguments: []).isDocument)
}

@Test func 공유_폴더에서도_찾고_압축을_푼다() throws {
    let fm = FileManager.default, bottle = try makeBottle(), mac = fm.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try fm.createDirectory(at: mac, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: bottle.directory); try? fm.removeItem(at: mac) }
    let files = BottleFiles(bottle: bottle, shared: mac), link = MacShare(files: files).sharedFolder
    try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.createDirectory(at: mac.appending(path: "안쪽"), withIntermediateDirectories: true)
    try Data("a".utf8).write(to: mac.appending(path: "안쪽/여행 계획.txt"))
    // 폴더가 이어지기 전에는 나오지 않는다.
    #expect(files.find("여행", limit: 5).isEmpty)
    try fm.createSymbolicLink(at: URL(filePath: link.path), withDestinationURL: mac)
    let found = files.find("여행", limit: 5)
    #expect(found.count == 1)
    // 맥의 진짜 자리가 아니라 윈도우에서 보이는 자리로 나온다.
    #expect(found.first?.url.path == link.path + "/안쪽/여행 계획.txt")
    #expect(found.first.map { files.contains($0.url) } == true)

    #expect(try tool("/usr/bin/zip", ["-qr", "묶음.zip", "안쪽"], in: mac) == 0)
    let folder = try Archive.unpack(link.appending(path: "묶음.zip"), in: files)
    #expect(try files.list(folder).map(\.name).contains("여행 계획.txt") && files.isShared(folder))
}

@Test func 지우기_취소는_하나가_없어도_나머지를_되돌린다() throws {
    let fm = FileManager.default, (files, downloads) = try drive(), bin = fm.temporaryDirectory.appending(path: UUID().uuidString)
    try fm.createDirectory(at: bin, withIntermediateDirectories: true)
    defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appending(path: "잠김").path); try? fm.removeItem(at: bin) }
    func item(_ name: String) -> (trashed: URL, old: URL) { (bin.appending(path: name), downloads.appending(path: URL(filePath: name).lastPathComponent)) }
    try fm.createDirectory(at: bin.appending(path: "잠김"), withIntermediateDirectories: true)
    for name in ["b", "잠김/c", "d"] { try Data(name.utf8).write(to: bin.appending(path: name)) }
    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: bin.appending(path: "잠김").path)

    let result = files.putBack([item("없음"), item("b"), item("잠김/c"), item("d")])
    #expect(try files.list(downloads).map(\.name).sorted() == ["b", "d"])
    #expect(result.left.map(\.old.lastPathComponent) == ["c"])
    #expect(result.problem?.hasPrefix("1개는 맥 휴지통에 없어") == true && result.problem?.contains("\n1개를 되돌리지") == true)

    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appending(path: "잠김").path)
    let again = files.putBack(result.left)
    #expect(again.left.isEmpty && again.problem == nil)
    #expect(try files.list(downloads).count == 3)
}

/// 진짜 설치 파일(WINRUNNER_STEAM_SETUP)이 있을 때만 끝까지 본다. 저장소에는 넣지 않는다.
@Test func 스팀_설치_파일은_Valve가_서명한_것만_받는다() throws {
    #expect(Authenticode.signer(of: Data()) == nil)
    #expect(Authenticode.signer(of: Data("MZ".utf8) + Data(count: 4096)) == nil)
    guard let path = ProcessInfo.processInfo.environment["WINRUNNER_STEAM_SETUP"] else { return }
    let file = try Data(contentsOf: URL(filePath: path))
    #expect(Authenticode.signer(of: file) == "Valve Corp." && Authenticode.isSigned(file, by: SteamInstall.companies))
    #expect(!Authenticode.isSigned(file, by: ["Microsoft Corporation"]))
    #expect(Authenticode.signer(of: Data([0]) + file) == nil && Authenticode.signer(of: (Data([0]) + file).dropFirst()) == "Valve Corp.")
    let pe = Int(file[60]) | Int(file[61]) << 8, signature = Int(file[pe + 152]) | Int(file[pe + 153]) << 8 | Int(file[pe + 154]) << 16
    for at in [2, 1000, signature / 2, signature - 1] { var bad = file; bad[at] ^= 1; #expect(Authenticode.signer(of: bad) == nil) }
    #expect(Authenticode.signer(of: file + Data(count: 8)) == nil && Authenticode.signer(of: file.prefix(signature)) == nil)
    // 서명 자리의 어디가 깨져도 꺼지지 않고, 다른 회사로 바뀌지도 않는다.
    for at in stride(from: signature, to: file.count, by: 97) { var bad = file; bad[at] ^= 0xFF; #expect([nil, "Valve Corp."].contains(Authenticode.signer(of: bad))) }
}
