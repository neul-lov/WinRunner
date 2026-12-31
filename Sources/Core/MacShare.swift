import CoreServices
import Foundation

/// 맥에서 복사한 파일을 윈도우 프로그램에 넘기고, 윈도우에서 맥으로 나가는 파일에 표시를 한다.
///
/// 윈도우 프로그램은 맥의 파일을 읽지 못한다(Isolation.swift). 그 길을 여는 대신 사용자가 복사한 파일만
/// 보틀의 C:\winrunner\clipboard\<클립보드 번호>\<순서>에 복사해 둔다. 받는 쪽은 engine/winemac-clipboard.patch다.
public struct MacShare: Sendable {
    public let files: BottleFiles
    private let home: URL
    private var clipboard: URL { files.drive.appending(path: "winrunner/clipboard", directoryHint: .isDirectory) }

    public init(files: BottleFiles, home: URL = URL(filePath: NSHomeDirectory())) {
        self.files = files
        self.home = home
    }

    // MARK: 클립보드의 파일

    /// Wine이 클립보드에 적은 것인지. 윈도우 프로그램은 없는 권한 대신 이 앱을 시켜 맥 파일을 가져오려고 맥 경로를 적어 둘 수 있다.
    public static func isFromWindows(types: [String]) -> Bool { types.contains { $0.hasPrefix("org.winehq.") } }

    public enum HandOver: Equatable, Sendable { case ready, tooBig, hidden, failed(String) }

    /// 디스크가 달라 진짜로 복사해야 할 때 묻지 않고 복사하는 크기
    static let limit = 500 << 20

    /// 윈도우로 넘어올 때 클립보드에 있던 맥 파일을 보틀 안에 복사한다. 같은 디스크에서는 APFS가 바로 끝내고 자리도 거의 쓰지 않는다.
    public func handOver(_ urls: [URL], number: Int) -> HandOver {
        let fm = FileManager.default
        let done = clipboard.appending(path: "\(number)"), work = clipboard.appending(path: "\(number).new")
        do {
            guard try prepare() else { return .failed(RunnerError.outsideDrive.localizedDescription) }
            // 열쇠나 앱의 자료가 있는 곳은 사용자가 직접 붙여 넣을 때만 가져온다.
            guard !urls.contains(where: isPrivate) else { return .hidden }
            guard urls.allSatisfy({ isOnSameDisk($0) }) || size(of: urls, upTo: Self.limit) < Self.limit else { return .tooBig }
            try? fm.removeItem(at: work)
            try fm.createDirectory(at: work, withIntermediateDirectories: false)
            for (index, url) in urls.enumerated() {
                let place = work.appending(path: "\(index)", directoryHint: .isDirectory)
                try fm.createDirectory(at: place, withIntermediateDirectories: false)
                let report = try files.importFromMac([url], into: place)
                guard report.copied == 1 else {
                    try? fm.removeItem(at: work)
                    return .failed(report.message)
                }
            }
            try? fm.removeItem(at: done) // 맥을 다시 켜면 번호가 처음부터 다시 시작해, 전의 다른 파일이 남아 있을 수 있다.
            try fm.moveItem(at: work, to: done)
            return .ready
        } catch {
            try? fm.removeItem(at: work)
            return .failed(error.localizedDescription)
        }
    }

    /// 전에 넘긴 것을 지운다. 지금 클립보드의 것과, 프로그램이 아직 올리는 중일 수 있는 한 시간 안의 것은 남긴다.
    public func tidy(keeping number: Int, now: Date = Date()) {
        guard (try? prepare()) == true,
              let old = try? FileManager.default.contentsOfDirectory(at: clipboard, includingPropertiesForKeys: nil) else { return }
        for url in old where url.lastPathComponent != "\(number)" && url.lastPathComponent.wholeMatch(of: /[0-9]+(\.new)?/) != nil {
            var info = stat()
            guard lstat(url.path, &info) == 0, now.timeIntervalSince1970 - Double(info.st_ctimespec.tv_sec) > 3600 else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// 윈도우 프로그램이 이 폴더를 보틀 밖을 가리키는 링크로 바꿔 놓았으면 거기에 쓰거나 지우지 않는다.
    private func prepare() throws -> Bool {
        try FileManager.default.createDirectory(at: clipboard, withIntermediateDirectories: true)
        return clipboard.resolvingSymlinksInPath().path == clipboard.path
    }

    private func isPrivate(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path, home = home.resolvingSymlinksInPath().path
        return path == home || (path + "/").hasPrefix(home + "/Library/") || path.contains("/.")
    }

    private func isOnSameDisk(_ url: URL) -> Bool {
        var a = stat(), b = stat()
        return stat(url.path, &a) == 0 && stat(files.drive.path, &b) == 0 && a.st_dev == b.st_dev
    }

    private func size(of urls: [URL], upTo limit: Int) -> Int {
        var total = 0
        for url in urls {
            total += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { continue }
            for case let file as URL in inside {
                total += (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if total >= limit { return total }
            }
        }
        return total
    }

    // MARK: 공유 폴더

    public static let folderName = "맥과 공유"

    /// 맥과 윈도우가 함께 보는 폴더. 맥의 홈 폴더에 있어 윈도우를 지워도 파일이 남고, 윈도우 바탕화면에는 그리로 가는 링크만 둔다.
    public static var macFolder: URL {
        #if DEBUG
        // 시험용 앱은 사용자의 폴더 대신 시험용 작업 폴더의 것을 쓴다.
        if let path = ProcessInfo.processInfo.environment["WINRUNNER_HOME"] { return URL(filePath: path + "/윈도우와 공유", directoryHint: .isDirectory) }
        #endif
        return URL(filePath: NSHomeDirectory() + "/윈도우와 공유", directoryHint: .isDirectory)
    }

    /// 폴더의 링크를 모두 푼 경로. 폴더 자리에 링크가 놓였으면 다른 맥 폴더가 열리지 않게 없는 것으로 본다.
    static func realPath(of shared: URL) -> String? {
        var info = stat()
        let path = shared.path.hasSuffix("/") ? String(shared.path.dropLast()) : shared.path
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    /// 윈도우에서 보이는 자리
    public var sharedFolder: URL { files.userFolder("Desktop").appending(path: Self.folderName, directoryHint: .isDirectory) }

    /// 폴더와 링크가 없으면 만든다. 그 자리에 다른 것이 있으면 지우지 않고 그만둔다.
    @discardableResult
    public func prepareSharedFolder() throws -> URL {
        let fm = FileManager.default, link = sharedFolder.path
        guard files.contains(sharedFolder.deletingLastPathComponent()) else { throw RunnerError.outsideDrive }
        if Self.realPath(of: files.shared) == nil { try fm.createDirectory(at: files.shared, withIntermediateDirectories: false) }
        guard let target = Self.realPath(of: files.shared) else { throw RunnerError.outsideDrive }
        if let old = try? fm.destinationOfSymbolicLink(atPath: link) {
            if old == target { return files.shared }
            try fm.removeItem(atPath: link)
        }
        rmdir(link) // 윈도우 프로그램이 링크를 지우고 만든 빈 폴더. 비어 있지 않으면 남는다.
        try fm.createDirectory(at: sharedFolder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: link, withDestinationPath: target)
        return files.shared
    }

    // MARK: 맥으로 나가는 파일

    /// 인터넷에서 받은 파일처럼 표시한다. 윈도우 프로그램이 맥용 실행 파일을 끼워 넣었을 때, 두 번 눌러도 macOS가 먼저 막거나 묻게 한다.
    /// 보틀과 공유 폴더 안의 것만 표시하고, 이미 표시된 것은 그대로 둔다.
    public func quarantine(_ urls: [URL]) {
        for url in urls where files.contains(url) {
            mark(url)
            guard let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in inside { mark(file) }
        }
    }

    private func mark(_ url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return }
        var path = url.path
        if info.st_mode & S_IFMT == S_IFLNK {
            // 표시가 없는 다른 파일로 이어지는 링크를 두는 것도 막는다. 그 밖의 것은 사용자의 파일이라 그대로 둔다.
            guard files.contains(url) else { return }
            path = url.resolvingSymlinksInPath().path
        }
        guard getxattr(path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) < 0 else { return }
        let value = String(format: "0083;%08x;WinRunner;", Int(Date().timeIntervalSince1970))
        // 읽기 전용 파일에는 표시를 달 수 없어 잠깐 푼다.
        if setxattr(path, "com.apple.quarantine", value, value.utf8.count, 0, XATTR_NOFOLLOW) != 0, errno == EACCES,
           lstat(path, &info) == 0, info.st_mode & S_IFMT != S_IFLNK, lchmod(path, info.st_mode & 0o7777 | S_IWUSR) == 0 {
            setxattr(path, "com.apple.quarantine", value, value.utf8.count, 0, XATTR_NOFOLLOW)
            lchmod(path, info.st_mode & 0o7777)
        }
    }

    /// 공유 폴더에 새로 생긴 파일을 macOS가 알려 줄 때만 표시한다. 살피며 돌지 않아 게임 중에도 하는 일이 없다.
    public final class Watch {
        private let stream: FSEventStreamRef

        public init?(_ share: MacShare) {
            final class Box { let share: MacShare; init(_ share: MacShare) { self.share = share } }
            let folder = share.files.shared
            // 끝낼 때 다른 스레드가 아직 쓰고 있을 수 있어 스트림이 상자를 쥐고 있게 한다.
            var context = FSEventStreamContext(version: 0, info: Unmanaged.passRetained(Box(share)).toOpaque(), retain: nil,
                                               release: { $0.map { Unmanaged<AnyObject>.fromOpaque($0).release() } }, copyDescription: nil)
            let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer
            guard let made = FSEventStreamCreate(nil, { _, info, _, paths, _, _ in
                guard let info, let paths = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] else { return }
                // 한꺼번에 많이 바뀌면 파일 대신 폴더만 알려 준다.
                Unmanaged<Box>.fromOpaque(info).takeUnretainedValue().share.quarantine(paths.map { URL(filePath: $0) })
            }, &context, [folder.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, UInt32(flags)) else { return nil }
            stream = made
            let queue = DispatchQueue(label: "winrunner.share", qos: .utility)
            FSEventStreamSetDispatchQueue(made, queue)
            FSEventStreamStart(made)
            queue.async { share.quarantine([folder]) } // 앱이 꺼져 있던 동안 생긴 것
        }

        deinit {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
