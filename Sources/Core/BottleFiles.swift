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

    /// 보틀 밖에서 하나만 함께 다루는 맥 폴더(MacShare.swift)
    public let shared: URL

    public init(bottle: Bottle, shared: URL = MacShare.macFolder) {
        self.shared = shared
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

    /// 윈도우 경로가 가리키는 파일. C: 드라이브 밖이거나 없으면 nil
    public func file(at windowsPath: String) -> URL? {
        exists(windowsPath) ? drive.appending(path: windowsPath.dropFirst(2).replacingOccurrences(of: "\\", with: "/")).standardizedFileURL : nil
    }

    public func contains(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        return path == drive.path || path.hasPrefix(drive.path + "/") || isShared(url)
    }

    /// 공유 폴더이거나 그 안의 것인지
    public func isShared(_ url: URL) -> Bool {
        guard let root = MacShare.realPath(of: shared) else { return false }
        let path = URL(filePath: root).resolvingSymlinksInPath().path, mine = url.resolvingSymlinksInPath().path
        return mine == path || mine.hasPrefix(path + "/")
    }

    public func list(_ folder: URL) throws -> [Item] {
        guard contains(folder) else { throw RunnerError.outsideDrive }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        // 링크인 공유 폴더는 그대로 열 수 없어 풀어서 읽고, 경로는 윈도우에서 보이는 대로 둔다.
        return try FileManager.default.contentsOfDirectory(at: folder.resolvingSymlinksInPath(), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            .map { folder.appending(path: $0.lastPathComponent, directoryHint: $0.hasDirectoryPath ? .isDirectory : .notDirectory) }
            .filter { $0.lastPathComponent.lowercased() != "desktop.ini" }
            .map { url in
                let v = try? url.resourceValues(forKeys: keys)
                // 공유 폴더는 링크라서 폴더로 나오지 않는다.
                return Item(url: url, isFolder: v?.isDirectory ?? false || url.lastPathComponent.precomposedStringWithCanonicalMapping == MacShare.folderName && isShared(url), size: v?.fileSize ?? 0, modified: v?.contentModificationDate ?? .distantPast)
            }
            .sorted(by: Order().comes)
    }

    /// 탐색기의 정렬. 폴더는 늘 먼저 온다.
    public struct Order: Equatable, Sendable {
        public enum Key: String, CaseIterable, Sendable { case name, date, size }
        public var key = Key.name
        public var isReversed = false
        public init() {}

        /// 같은 기준을 다시 고르면 거꾸로 한다. 날짜와 크기는 새것과 큰 것부터 보여 준다.
        public mutating func choose(_ new: Key) {
            isReversed = new == key ? !isReversed : new != .name
            key = new
        }

        public func comes(_ a: Item, before b: Item) -> Bool {
            if a.isFolder != b.isFolder { return a.isFolder }
            let (x, y) = isReversed ? (b, a) : (a, b)
            switch key {
            case .date where a.modified != b.modified: return x.modified < y.modified
            case .size where a.size != b.size && !a.isFolder: return x.size < y.size
            case .name: return x.name.localizedStandardCompare(y.name) == .orderedAscending
            default: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }

    /// 이름을 바꿀 때 실수로 확장자를 빠뜨리면 프로그램이나 문서로 열 수 없으므로 원래 것을 붙여 준다.
    /// '게임 1.2'의 .2처럼 확장자로 보이지 않는 것은 빠뜨린 것으로 본다. 확장자를 일부러 바꾼 것은 그대로 둔다.
    public static func keepingType(of old: String, in new: String) -> String {
        let new = new.trimmingCharacters(in: .whitespaces)
        let type = (old as NSString).pathExtension, typed = (new as NSString).pathExtension
        guard !type.isEmpty, !new.isEmpty, typed.caseInsensitiveCompare(type) != .orderedSame, !new.lowercased().hasPrefix(old.lowercased()) else { return new }
        // 실행하는 파일은 조금이라도 헷갈리면 붙인다. 빠지면 켤 수 없다.
        let runs = ["exe", "msi", "lnk", "url", "bat", "cmd"].contains(type.lowercased())
        let looksReal = typed.wholeMatch(of: /[A-Za-z][A-Za-z0-9]{0,4}|7z|3gp/) != nil
        return runs || !looksReal ? new + "." + type : new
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

    /// 맥 휴지통으로 옮기고 휴지통 안의 자리를 알려 준다. 되돌릴 수 있다.
    @discardableResult
    public func trash(_ url: URL) throws -> URL? {
        try check(changing: url)
        var place: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &place)
        return place as URL?
    }

    /// 휴지통에서 원래 자리로 되돌린다. 그 사이 같은 이름이 생겼으면 뒤에 숫자를 붙인다.
    public func putBack(_ trashed: URL, to old: URL) throws {
        let folder = old.deletingLastPathComponent()
        guard contains(folder) else { throw RunnerError.outsideDrive }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: trashed, to: unused(old.lastPathComponent, in: folder))
    }

    /// 여러 개를 되돌린다. 하나가 안 되어도 계속하고, 되돌리지 못했지만 아직 휴지통에 있는 것과 사용자에게 할 말을 돌려준다.
    public func putBack(_ items: [(trashed: URL, old: URL)]) -> (left: [(trashed: URL, old: URL)], problem: String?) {
        var left: [(trashed: URL, old: URL)] = [], gone = 0, reason: String?
        for item in items {
            do { try putBack(item.trashed, to: item.old) } catch {
                // 휴지통을 읽을 수 없을 때도 없다고 나오지 않게, 확실히 없을 때만 포기한다.
                var info = stat()
                if lstat(item.trashed.path, &info) != 0, errno == ENOENT { gone += 1 } else { left.append(item); reason = reason ?? error.localizedDescription }
            }
        }
        let lines = [gone > 0 ? "\(gone)개는 맥 휴지통에 없어 되돌리지 못했습니다." : nil, reason.map { "\(left.count)개를 되돌리지 못했습니다. \($0)" }].compactMap { $0 }
        return (left, lines.isEmpty ? nil : lines.joined(separator: "\n"))
    }

    /// 이름에 이 말이 든 것을 바탕 화면, 문서, 다운로드 같은 사용자 폴더에서 찾는다. 프로그램이 쓰는 AppData는 보지 않는다.
    /// 이름이 그 말로 시작하는 것이 먼저, 그다음은 최근에 바뀐 것이 먼저다.
    public func find(_ text: String, limit: Int) -> [Item] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey], began = Date()
        var found: [(item: Item, starts: Bool)] = []
        let link = MacShare(files: self).sharedFolder, isOpen = isShared(link)
        let folders = users.flatMap { user in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Videos"].map { drive.appending(path: "users/\(user)/\($0)", directoryHint: .isDirectory) } }
            .filter { contains($0) && (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true }
        // 맥과 공유하는 폴더는 링크라서 바탕 화면을 훑을 때 나오지 않는다. 풀어서 읽고, 경로는 윈도우에서 보이는 대로 둔다.
        for folder in folders + (isOpen ? [link] : []) {
            let real = folder.resolvingSymlinksInPath()
            guard let all = FileManager.default.enumerator(at: real, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in all {
                if Task.isCancelled || Date().timeIntervalSince(began) > 1.5 { break } // 파일이 아주 많아도 기다리게 하지 않는다.
                let name = url.lastPathComponent
                guard let range = name.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]), name.lowercased() != "desktop.ini" else { continue }
                let v = try? url.resourceValues(forKeys: keys)
                guard v?.isSymbolicLink != true else { continue }
                let inside = url.resolvingSymlinksInPath().path.dropFirst(real.path.count).drop { $0 == "/" }
                let shown = isOpen && folder == link ? link.appending(path: String(inside), directoryHint: v?.isDirectory == true ? .isDirectory : .notDirectory) : url
                found.append((Item(url: shown, isFolder: v?.isDirectory ?? false, size: v?.fileSize ?? 0, modified: v?.contentModificationDate ?? .distantPast), range.lowerBound == name.startIndex))
            }
        }
        return found.sorted { $0.starts != $1.starts ? $0.starts : $0.item.modified > $1.item.modified }.prefix(limit).map(\.item)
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
            // 공유 폴더를 통째로 복사하면 링크가 아니라 든 것을 복사한다.
            let source = !moving && isShared(url) && !isShared(url.deletingLastPathComponent()) ? url.resolvingSymlinksInPath() : url
            if moving { try FileManager.default.moveItem(at: url, to: target) } else { try FileManager.default.copyItem(at: source, to: target) }
        }
    }

    /// 맥에서 가져온 결과. 사용자에게 무엇이 달라졌는지 알려 준다.
    public struct ImportReport: Equatable, Sendable {
        /// 고른 것 가운데 들어간 수. 폴더는 하나로 센다.
        public var copied = 0
        /// 이름을 바꿔 넣은 것. 폴더 안의 것도 든다.
        public var renamed: [Renamed] = []
        public var skipped: [Skipped] = []
        public struct Renamed: Equatable, Sendable { public let from, to: String }
        public struct Skipped: Equatable, Sendable { public let name, reason: String }

        public var message: String {
            func list(_ items: [String]) -> String { items.prefix(3).joined(separator: ", ") + (items.count > 3 ? " 외 \(items.count - 3)개" : "") }
            var lines = [copied > 0 ? "\(copied)개를 복사했습니다." : "복사한 파일이 없습니다."]
            if !renamed.isEmpty { lines.append("윈도우에서 쓸 수 없는 이름은 바꿔 넣었습니다: " + list(renamed.map { "\($0.from) → \($0.to)" })) }
            if !skipped.isEmpty { lines.append("복사하지 못했습니다: " + list(skipped.map { "\($0.name)(\($0.reason))" })) }
            return lines.joined(separator: "\n")
        }
    }

    /// 사용자가 고른 맥 파일을 보틀 안으로 복사한다. 원본은 그대로 둔다. 하나가 안 되어도 나머지는 계속한다.
    public func importFromMac(_ urls: [URL], into folder: URL) throws -> ImportReport {
        guard contains(folder) else { throw RunnerError.outsideDrive }
        var report = ImportReport()
        for url in urls where bringIn(url, to: folder, &report) { report.copied += 1 }
        return report
    }

    private func bringIn(_ url: URL, to folder: URL, _ report: inout ImportReport) -> Bool {
        let old = url.lastPathComponent, name = Self.windowsName(old)
        var target = unused(name, in: folder)
        // 맥은 이름의 /를 :로 적어 둔다. Finder에서 보이는 대로 알려 준다.
        let shown = old.replacingOccurrences(of: ":", with: "/")
        do {
            let type = try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
            switch type {
            case .typeDirectory?:
                if Self.isPlain(url), (try? FileManager.default.copyItem(at: url, to: target)) != nil { break }
                // 안에 이름을 바꾸거나 읽지 못하는 것이 있으면 하나씩 옮긴다.
                try? FileManager.default.removeItem(at: target)
                target = unused(name, in: folder)
                let items = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
                if name != old { report.renamed.append(.init(from: shown, to: target.lastPathComponent)) }
                for item in items { _ = bringIn(item, to: target, &report) }
                return true
            case .typeRegular?, .typeSymbolicLink?:
                do { try FileManager.default.copyItem(at: url, to: target) } catch {
                    try? FileManager.default.removeItem(at: target) // 복사하다 만 파일을 남기지 않는다.
                    throw error
                }
            default:
                report.skipped.append(.init(name: shown, reason: "파일이 아님"))
                return false
            }
            if name != old { report.renamed.append(.init(from: shown, to: target.lastPathComponent)) }
            return true
        } catch {
            let code = (error as? CocoaError)?.code
            let reason = switch code {
            case .fileReadNoPermission?, .fileWriteNoPermission?: "읽을 권한이 없음"
            case .fileNoSuchFile?, .fileReadNoSuchFile?: "파일이 없어짐"
            case .fileWriteOutOfSpace?: "맥의 저장 공간이 부족함"
            default: error.localizedDescription
            }
            report.skipped.append(.init(name: shown, reason: reason))
            return false
        }
    }

    /// 폴더 안의 이름이 모두 그대로 쓸 수 있는지. 그러면 통째로 복사하는 쪽이 훨씬 빠르다.
    private static func isPlain(_ folder: URL) -> Bool {
        var failed = false
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey],
                                                       errorHandler: { _, _ in failed = true; return false }) else { return false }
        for case let url as URL in all {
            let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey])
            guard v?.isRegularFile == true || v?.isDirectory == true || v?.isSymbolicLink == true,
                  windowsName(url.lastPathComponent) == url.lastPathComponent else { return false }
        }
        return !failed
    }

    /// 윈도우가 쓸 수 있는 이름. 쓸 수 없는 글자는 _로 바꾸고, 끝의 점과 빈칸은 윈도우가 떼어 버리므로 미리 뗀다.
    public static func windowsName(_ name: String) -> String {
        // 이모지를 잇는 글자처럼 이름에 써도 되는 것까지 바꾸지 않게 제어 문자는 윈도우가 막는 것만 본다.
        var clean = String(String.UnicodeScalarView(name.unicodeScalars.map { $0.value < 32 || "\\/:*?\"<>|".unicodeScalars.contains($0) ? "_" : $0 }))
        while clean.hasSuffix(".") || clean.hasSuffix(" ") { clean.removeLast() }
        if clean.isEmpty { return "_" }
        // CON이나 COM1은 확장자를 붙여도 장치 이름으로 읽힌다.
        let base = clean.prefix { $0 != "." }.trimmingCharacters(in: .whitespaces).uppercased()
        let isDevice = ["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$"].contains(base)
            || (base.count == 4 && (base.hasPrefix("COM") || base.hasPrefix("LPT")) && "0123456789¹²³".contains(base.last!))
        return isDevice ? "_" + clean : clean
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
        if isShared(parent) { return }
        let path = parent.appending(path: url.lastPathComponent).path.dropFirst(drive.path.count + 1).lowercased()
        let locked = ["windows", "users", "programdata", "program files", "program files (x86)", "winrunner"]
        // 사용자 폴더와 그 안의 바탕 화면, 문서 같은 폴더도 없어지면 프로그램이 파일을 저장하지 못한다.
        let parts = path.split(separator: "/")
        let isUserFolder = parts.first == "users" && (parts.count == 2 || parts.count == 3 &&
            ["desktop", "documents", "downloads", "pictures", "music", "videos", "appdata"].contains(parts[2])
            || parts.count == 4 && parts[2] == "desktop" && parts[3].precomposedStringWithCanonicalMapping == MacShare.folderName)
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
        return unused(try valid(name), in: folder, taken: taken)
    }

    /// 이름이 겹치면 뒤에 숫자를 붙인다.
    func unused(_ name: String, in folder: URL, taken: Set<URL> = []) -> URL { Self.unused(name, in: folder, taken: taken) }

    static func unused(_ name: String, in folder: URL, taken: Set<URL> = []) -> URL {
        let first = folder.appending(path: name)
        let base = first.deletingPathExtension().lastPathComponent, type = first.pathExtension
        for number in 1... {
            let url = number == 1 ? first : folder.appending(path: "\(base) (\(number))" + (type.isEmpty ? "" : ".\(type)"))
            if !taken.contains(url), !FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return first
    }
}
