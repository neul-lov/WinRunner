import Foundation

/// 로그가 끝없이 쌓이거나 커지지 않게 한다.
enum LogFiles {
    static let kept = 20
    static let limit = 50 << 20
    private static let head = 1 << 20, tail = 10 << 20

    /// 새것부터 20개만 남긴다. 켜져 있는 프로그램이 쓰는 로그는 지우지 않는다. 지워도 보이지 않는 채로 계속 커지기 때문이다.
    /// files는 새것이 먼저 오는 목록이다.
    static func tidy(_ files: [URL], inUse: () -> Set<String>) {
        for file in files { cut(file) }
        let old = files.dropFirst(kept)
        guard !old.isEmpty else { return }
        let used = inUse()
        for file in old where !used.contains(realPath(file)) { try? FileManager.default.removeItem(at: file) }
    }

    /// 맥이 알려 주는 경로와 같은 모양. Foundation은 /private를 떼어 버려 쓸 수 없다.
    private static func realPath(_ file: URL) -> String {
        guard let path = realpath(file.path, nil) else { return file.path }
        defer { free(path) }
        return String(cString: path)
    }

    /// 너무 커진 로그는 시작 부분과 마지막 부분만 남긴다. 꺼진 이유는 그 둘에 적힌다. 쓰는 중이어도 된다(O_APPEND로 열었으므로 뒤에 이어진다).
    @discardableResult
    static func cut(_ file: URL, over limit: Int = limit, head: Int = head, tail: Int = tail) -> Bool {
        guard let handle = try? FileHandle(forUpdating: file), let size = try? handle.seekToEnd(), size > UInt64(limit), limit >= head + tail else { return false }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: size - UInt64(tail))
            let end = try handle.read(upToCount: tail) ?? Data()
            try handle.truncate(atOffset: UInt64(head))
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("\n---- 로그가 너무 커서 가운데를 지웠습니다 ----\n".utf8) + end)
            return true
        } catch { return false }
    }

    /// 늘 맨 뒤에 이어 쓰도록 연다. 그래야 켜져 있는 동안 가운데를 지워도 다음 줄이 제자리에 붙는다.
    static func append(to file: URL) throws -> FileHandle {
        let opened = open(file.path, O_WRONLY | O_APPEND | O_CLOEXEC)
        guard opened >= 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: file.path]) }
        return FileHandle(fileDescriptor: opened, closeOnDealloc: true)
    }

    /// 켜져 있는 동안 1분에 한 번 크기를 본다. 돌려준 것을 끊으면 멈춘다.
    static func watch(_ file: URL) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 60, repeating: 60, leeway: .seconds(20))
        timer.setEventHandler { cut(file) }
        timer.resume()
        return timer
    }

    /// 로그에 적을 인자. 로그인 정보가 든 주소나 값은 가리고, 파일 경로와 옵션 이름만 남긴다.
    static func shown(_ argument: String) -> String {
        if let scheme = argument.firstRange(of: "://") { return argument[..<scheme.upperBound] + "…" }
        if let equal = argument.firstIndex(of: "=") { return argument[...equal] + "…" }
        let isPath = argument.dropFirst().hasPrefix(":\\"), isOption = argument.hasPrefix("-") || argument.hasPrefix("/")
        return isPath || isOption && argument.count <= 40 ? argument : "…"
    }
}
