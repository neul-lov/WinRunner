import Foundation

/// 보틀의 C: 드라이브 안에서만 파일을 다룬다. 링크를 따라가 보틀 밖으로 나가는 경로는 모두 거부한다.
public struct BottleFiles: Sendable {
    public struct Item: Equatable, Sendable, Identifiable {
        public let url: URL
        public let isFolder: Bool
        public let size: Int
        public let modified: Date
        public var id: String { url.path }
        public var name: String { url.lastPathComponent }
    }

    public let drive: URL

    public init(bottle: Bottle) {
        drive = bottle.prefix.appending(path: "drive_c", directoryHint: .isDirectory).resolvingSymlinksInPath()
    }

    /// 공용 폴더를 뺀 윈도우 사용자 이름. 지금 맥 사용자와 같은 이름이 먼저 온다.
    public var users: [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: drive.path + "/users")) ?? []
        return names.filter { !$0.hasPrefix(".") && $0 != "Public" }
            .sorted { ($0 == NSUserName() ? 0 : 1, $0) < ($1 == NSUserName() ? 0 : 1, $1) } + (names.contains("Public") ? ["Public"] : [])
    }

    /// 사용자의 Desktop, Documents, Downloads 같은 폴더
    public func userFolder(_ name: String) -> URL {
        drive.appending(path: "users/\(users.first ?? NSUserName())/\(name)", directoryHint: .isDirectory)
    }

    public func windowsPath(_ url: URL) -> String {
        let root = drive.path, path = url.standardizedFileURL.path
        let inside = path.hasPrefix(root) ? String(path.dropFirst(root.count)) : path
        return "C:" + (inside.isEmpty ? "\\" : inside.replacingOccurrences(of: "/", with: "\\"))
    }

    /// 주소 표시줄에 적은 C:\ 경로를 폴더로 바꾼다.
    public func folder(at windowsPath: String) -> URL? {
        var path = windowsPath.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\", with: "/")
        guard path.lowercased().hasPrefix("c:") else { return nil }
        path.removeFirst(2)
        let url = drive.appending(path: path, directoryHint: .isDirectory).standardizedFileURL
        var isFolder: ObjCBool = false
        guard contains(url), FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else { return nil }
        // 대소문자를 다르게 적어도 실제 폴더 이름으로 보여 준다.
        func real(_ url: URL) -> String? { try? url.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath }
        guard let root = real(drive), let path = real(url), path.hasPrefix(root + "/") else { return url }
        return drive.appending(path: String(path.dropFirst(root.count + 1)), directoryHint: .isDirectory)
    }

    /// C:\로 시작하는 경로에 파일이나 폴더가 있는지
    public func exists(_ windowsPath: String) -> Bool {
        guard windowsPath.lowercased().hasPrefix("c:") else { return false }
        let url = drive.appending(path: windowsPath.dropFirst(2).replacingOccurrences(of: "\\", with: "/")).standardizedFileURL
        return contains(url) && FileManager.default.fileExists(atPath: url.path)
    }

    public func contains(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        return path == drive.path || path.hasPrefix(drive.path + "/")
    }

    public func list(_ folder: URL) throws -> [Item] {
        guard contains(folder) else { throw RunnerError.outsideDrive }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            .filter { $0.lastPathComponent.lowercased() != "desktop.ini" }
            .map { url in
                let v = try? url.resourceValues(forKeys: keys)
                return Item(url: url, isFolder: v?.isDirectory ?? false, size: v?.fileSize ?? 0, modified: v?.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.isFolder != $1.isFolder ? $0.isFolder : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: 바꾸기

    @discardableResult
    public func create(folder: Bool, named name: String, in parent: URL) throws -> URL {
        let url = try free(name, in: parent)
        if folder {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        } else {
            try Data().write(to: url, options: .withoutOverwriting)
        }
        return url
    }

    public func rename(_ url: URL, to name: String) throws {
        try check(changing: url)
        guard name != url.lastPathComponent else { return }
        let target = url.deletingLastPathComponent().appending(path: try valid(name))
        // 대소문자만 바꾸는 것은 같은 파일이라 허용한다.
        if FileManager.default.fileExists(atPath: target.path), name.lowercased() != url.lastPathComponent.lowercased() {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: target.path])
        }
        try FileManager.default.moveItem(at: url, to: target)
    }

    /// 맥 휴지통으로 옮긴다. 되돌릴 수 있다.
    public func trash(_ url: URL) throws {
        try check(changing: url)
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    /// 보틀 안에서 복사하거나 옮긴다. 이름이 겹치면 뒤에 숫자를 붙인다.
    public func paste(_ urls: [URL], into folder: URL, moving: Bool) throws {
        for url in urls {
            if moving { try check(changing: url) } else if !contains(url) { throw RunnerError.outsideDrive }
            if moving, url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path { continue }
            guard !(folder.resolvingSymlinksInPath().path + "/").hasPrefix(url.resolvingSymlinksInPath().path + "/") else {
                throw CocoaError(.fileWriteInvalidFileName, userInfo: [NSLocalizedDescriptionKey: "폴더를 자기 자신 안에 넣을 수 없습니다."])
            }
            let target = try free(url.lastPathComponent, in: folder)
            if moving { try FileManager.default.moveItem(at: url, to: target) } else { try FileManager.default.copyItem(at: url, to: target) }
        }
    }

    /// 사용자가 고른 맥 파일을 보틀 안으로 복사한다. 원본은 그대로 둔다.
    public func importFromMac(_ urls: [URL], into folder: URL) throws {
        for url in urls { try FileManager.default.copyItem(at: url, to: free(url.lastPathComponent, in: folder)) }
    }

    /// 인터넷에서 받을 파일의 자리. 사이트가 준 이름에서 윈도우나 맥이 특별하게 보는 글자는 뺀다.
    /// taken은 받기로 했지만 아직 파일이 생기지 않았을 수 있는 자리다.
    public func newDownload(named suggested: String, taken: Set<URL> = []) throws -> URL {
        let folder = userFolder("Downloads")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bad = CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)
        let clean = String(suggested.unicodeScalars.map { bad.contains($0) ? "_" : Character($0) })
        // 뒤에서 자르면 확장자는 남지만 점이나 빈칸으로 시작할 수 있어 그다음에 다듬는다.
        let name = String(clean.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).suffix(120)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return try free(name.isEmpty ? "받은 파일" : name, in: folder, taken: taken)
    }

    /// 드라이브 자체와 윈도우 시스템 폴더, 사용자 폴더의 뿌리는 바꾸지 못하게 한다.
    private func check(changing url: URL) throws {
        // 링크 자체를 다루는 것이므로 부모 폴더만 따라가 본다.
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
        guard contains(parent), url.lastPathComponent != "..", url.lastPathComponent != "." else { throw RunnerError.outsideDrive }
        let path = parent.appending(path: url.lastPathComponent).path.dropFirst(drive.path.count + 1).lowercased()
        let locked = ["windows", "users", "programdata", "program files", "program files (x86)", "winrunner"]
        // 사용자 폴더와 그 안의 바탕 화면, 문서 같은 폴더도 없어지면 프로그램이 파일을 저장하지 못한다.
        let parts = path.split(separator: "/")
        let isUserFolder = parts.first == "users" && (parts.count == 2 || parts.count == 3 &&
            ["desktop", "documents", "downloads", "pictures", "music", "videos", "appdata"].contains(parts[2]))
        if parent.path == drive.deletingLastPathComponent().path || locked.contains(path) || path.hasPrefix("windows/") || isUserFolder {
            throw CocoaError(.fileWriteNoPermission, userInfo: [NSLocalizedDescriptionKey: "윈도우가 쓰는 폴더라서 바꿀 수 없습니다."])
        }
    }

    private func valid(_ name: String) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.hasPrefix("."), !name.hasSuffix("."),
              name.rangeOfCharacter(from: CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)) == nil else {
            throw RunnerError.badFileName
        }
        return name
    }

    private func free(_ name: String, in folder: URL, taken: Set<URL> = []) throws -> URL {
        guard contains(folder) else { throw RunnerError.outsideDrive }
        let first = folder.appending(path: try valid(name))
        let base = first.deletingPathExtension().lastPathComponent, type = first.pathExtension
        for number in 1... {
            let url = number == 1 ? first : folder.appending(path: "\(base) (\(number))" + (type.isEmpty ? "" : ".\(type)"))
            if !taken.contains(url), !FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return first
    }
}
