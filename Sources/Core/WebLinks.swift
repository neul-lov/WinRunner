import Foundation

/// 윈도우 프로그램이 인터넷 주소를 열 때 Wine은 맥의 브라우저를 연다. 윈도우 화면에서는 가려져 보이지 않으므로,
/// 주소를 이 앱이 받아 인터넷 창으로 연다. 게임의 로그인 주소에는 로그인 정보가 들어 있어 디스크에 남기지 않는다.
/// 그래서 파일이 아니라 이름 있는 파이프로 받는다. 앱이 꺼져 있으면 주소는 어디에도 남지 않고 사라진다.
public final class WebLinks {
    /// Wine의 winebrowser가 실행할 명령. 주소는 마지막 인자($0)로 붙는다. 쉼표를 쓰면 여러 명령으로 나뉜다.
    /// 파이프가 없으면 아무것도 만들지 않고, 받을 앱이 없어도 기다리지 않게 읽기와 쓰기로 함께 연다.
    static let receiver = #"/bin/sh -c "p=\"$WINEPREFIX/drive_c/winrunner/links\"; [ -p \"$p\" ] && printf '%s\n' \"$0\" 1<> \"$p\"""#

    public let bottle: Bottle
    private let path: String
    private var pipe: Int32 = -1
    private var rest = Data()

    public init(bottle: Bottle) {
        self.bottle = bottle
        let folder = bottle.prefix.appending(path: "drive_c/winrunner", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        path = folder.appending(path: "links").path
        unlink(path + ".taken") // 예전 버전은 주소를 파일에 적었다. 남아 있으면 지운다.
        connect()
    }

    deinit { if pipe >= 0 { close(pipe) } }

    /// 연 파이프가 그 자리에 그대로 있는지 보고, 없거나 다른 것으로 바뀌었으면 새로 만든다.
    private func connect() {
        var there = stat(), mine = stat()
        if pipe >= 0, lstat(path, &there) == 0, fstat(pipe, &mine) == 0, there.st_ino == mine.st_ino, there.st_dev == mine.st_dev { return }
        if pipe >= 0 { close(pipe) }
        pipe = -1
        if lstat(path, &there) == 0, there.st_mode & S_IFMT != S_IFIFO { unlink(path) }
        mkfifo(path, 0o600)
        let opened = open(path, O_RDWR | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard opened >= 0 else { return }
        guard fstat(opened, &mine) == 0, mine.st_mode & S_IFMT == S_IFIFO else { close(opened); return }
        pipe = opened
    }

    /// 새로 온 주소를 읽는다. 한꺼번에 많이 와도 마지막 다섯 개만 연다.
    public func take() -> [URL] {
        connect()
        guard pipe >= 0 else { return [] }
        var bytes = [UInt8](repeating: 0, count: 16384)
        for _ in 0..<64 {
            let count = read(pipe, &bytes, bytes.count)
            guard count > 0 else { break }
            rest.append(contentsOf: bytes[..<count])
        }
        guard let end = rest.lastIndex(of: 10) else {
            if rest.count > 1 << 20 { rest = Data() }
            return []
        }
        let text = String(decoding: rest[...end], as: UTF8.self)
        rest = Data(rest[(end + 1)...])
        return text.split(whereSeparator: \.isNewline).compactMap { URL(string: String($0)) }
            .filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }.suffix(5)
    }
}
