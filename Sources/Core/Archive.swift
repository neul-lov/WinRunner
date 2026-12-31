import Foundation

/// 압축 파일 풀기. Wine에는 압축을 푸는 프로그램이 없어 맥에 들어 있는 bsdtar로 푼다.
public enum Archive {
    public enum Problem: LocalizedError, Equatable {
        case needsPassword, failed(String)
        public var errorDescription: String? {
            switch self {
            case .needsPassword: "암호가 걸린 압축 파일입니다."
            case .failed(let reason): "압축을 풀지 못했습니다. " + reason
            }
        }
    }

    private static let types = ["zip", "7z", "rar", "tar", "tgz", "tbz", "txz", "iso", "cab"]

    public static func opens(_ file: URL) -> Bool { stem(of: file.lastPathComponent) != nil }

    /// 압축 파일의 이름에서 뒤를 뺀 것. 압축 파일이 아니면 nil
    static func stem(of name: String) -> String? {
        let name = name as NSString, inner = name.deletingPathExtension as NSString, type = name.pathExtension.lowercased()
        if ["gz", "bz2", "xz"].contains(type), inner.pathExtension.lowercased() == "tar" { return inner.deletingPathExtension }
        return types.contains(type) ? inner as String : nil
    }

    /// 같은 폴더에 압축 파일과 이름이 같은 새 폴더를 만들어 푼다. 다 풀 때까지는 숨은 폴더에 두어 반쪽만 남지 않게 한다.
    public static func unpack(_ file: URL, in files: BottleFiles, password: String? = nil) throws -> URL {
        let parent = file.deletingLastPathComponent(), manager = FileManager.default
        guard files.contains(file), files.contains(parent), let stem = stem(of: file.lastPathComponent) else { throw RunnerError.outsideDrive }
        let staging = parent.appending(path: ".winrunner-\(UUID().uuidString)", directoryHint: .isDirectory)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer {
            if manager.fileExists(atPath: staging.path) { open(staging); try? manager.removeItem(at: staging) }
        }
        // 절대 경로와 ..은 bsdtar가 막고, 링크를 거쳐 밖에 쓰는 것도 막는다(-P를 주지 않는다).
        var arguments = ["-x", "-f", file.path, "-C", staging.path, "--no-same-owner", "--no-same-permissions", "--no-xattrs", "--no-acls", "--no-fflags"]
        if let password { arguments += ["--passphrase", password] }
        if file.pathExtension.lowercased() == "zip", let charset = zipCharset(file) { arguments += ["--options", "zip:hdrcharset=" + charset] }
        let (code, message) = try run(arguments)
        guard code == 0 else {
            if message.localizedCaseInsensitiveContains("passphrase") || message.localizedCaseInsensitiveContains("encrypt") { throw Problem.needsPassword }
            if message.contains("No space left") { throw Problem.failed("맥의 저장 공간이 부족합니다.") }
            throw Problem.failed("파일이 망가졌거나 지원하지 않는 형식입니다.")
        }
        try clean(staging)
        // 안에 폴더 하나만 들어 있으면 폴더 속에 폴더가 겹치지 않게 그것을 꺼낸다.
        let inside = try manager.contentsOfDirectory(at: staging, includingPropertiesForKeys: [.isDirectoryKey])
        let only = inside.count == 1 && (try? inside[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true ? inside[0] : nil
        let target = files.unused(BottleFiles.windowsName(only?.lastPathComponent ?? stem), in: parent)
        try manager.moveItem(at: only ?? staging, to: target)
        return target
    }

    private static func run(_ arguments: [String]) throws -> (Int32, String) {
        let process = Process(), errors = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/bsdtar")
        process.arguments = arguments
        process.environment = ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
        // 파일마다 한 줄씩 나올 수 있어 앞쪽만 남기고 끝까지 읽는다. 읽지 않으면 bsdtar가 멈춘다.
        var message = Data()
        while case let part = errors.fileHandleForReading.availableData, !part.isEmpty { if message.count < 65_536 { message.append(part) } }
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: message, as: UTF8.self))
    }

    /// 읽거나 지울 수 없는 권한으로 든 폴더를 연다.
    private static func open(_ folder: URL) {
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return }
        for case let url as URL in all { allow(url) }
    }

    private static func allow(_ url: URL) {
        let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard v?.isSymbolicLink != true else { return }
        try? FileManager.default.setAttributes([.posixPermissions: v?.isDirectory == true ? 0o755 : 0o644], ofItemAtPath: url.path)
    }

    /// 보틀 밖을 가리킬 수 있는 링크를 지우고, 윈도우가 쓸 수 없는 이름을 바꾼다.
    private static func clean(_ folder: URL) throws {
        let manager = FileManager.default
        for url in try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) {
            let v = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if v.isSymbolicLink == true { try manager.removeItem(at: url); continue }
            allow(url)
            if v.isDirectory == true { try clean(url) }
            let name = BottleFiles.windowsName(url.lastPathComponent)
            if name != url.lastPathComponent { try manager.moveItem(at: url, to: BottleFiles.unused(name, in: folder)) }
        }
    }

    /// 한국어 윈도우에서 만든 zip은 이름이 CP949인데 그렇다는 표시가 없다. 적힌 이름을 보고 고른다. 정할 것이 없으면 nil
    static func zipCharset(_ file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file), let size = try? handle.seekToEnd() else { return nil }
        defer { try? handle.close() }
        // 맨 끝의 목차 자리(EOCD)에서 목차를 찾는다.
        let length = min(size, 65_557)
        guard (try? handle.seek(toOffset: size - length)) != nil, let end = try? handle.readToEnd().map({ [UInt8]($0) }), end.count >= 22 else { return nil }
        func number(_ bytes: [UInt8], _ at: Int, _ count: Int) -> Int { (0..<count).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) } }
        guard let at = stride(from: end.count - 22, through: 0, by: -1).first(where: { number(end, $0, 4) == 0x0605_4B50 }) else { return nil }
        let start = number(end, at + 16, 4), count = min(number(end, at + 12, 4), 32 << 20)
        guard start < size, (try? handle.seek(toOffset: UInt64(start))) != nil, let list = try? handle.read(upToCount: count).map({ [UInt8]($0) }) else { return nil }
        var names = Data(), i = 0
        while i + 46 <= list.count, number(list, i, 4) == 0x0201_4B50 {
            let name = number(list, i + 28, 2), next = i + 46 + name + number(list, i + 30, 2) + number(list, i + 32, 2)
            guard i + 46 + name <= list.count else { break }
            if number(list, i + 8, 2) & 0x800 == 0, list[(i + 46)..<(i + 46 + name)].contains(where: { $0 > 127 }) { names.append(contentsOf: list[(i + 46)..<(i + 46 + name)] + [10]) }
            i = next
        }
        guard !names.isEmpty else { return nil }
        if String(data: names, encoding: .utf8) != nil { return "UTF-8" }
        func reads(_ encoding: CFStringEncodings) -> Bool {
            String(data: names, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue)))) != nil
        }
        return reads(.dosKorean) ? "CP949" : reads(.dosJapanese) ? "CP932" : nil
    }
}
