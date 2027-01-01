import Foundation

/// 윈도우 프로그램에서 맥의 개인 폴더로 가는 길을 막는다.
///
/// Wine은 z: 드라이브로 맥 전체를, 사용자 폴더의 링크로 문서와 다운로드 등을 연다. 링크를 지워도
/// 연결된 USB 디스크는 실행할 때마다 다시 d:로 붙고, \\?\unix 경로로 맥 파일을 직접 열 수도 있다.
/// 그래서 링크를 끊고, macOS 샌드박스로 한 번 더 막는다. 그래도 완전한 격리는 아니다.
public enum Isolation {
    /// 보틀 밖을 가리키는 링크의 경로(보틀 기준). 비어 있으면 연결이 꺼진 상태다.
    public static func outsideLinks(in prefix: URL, shared: URL = MacShare.macFolder) -> [String] {
        links(in: prefix, shared: shared).map(\.relative).sorted()
    }

    /// 드라이브 링크는 지우고, 사용자 폴더 링크는 보틀 안의 빈 폴더로 바꾼다.
    static func disconnect(prefix: URL, shared: URL = MacShare.macFolder) throws {
        let fm = FileManager.default
        let found = links(in: prefix, shared: shared)
        guard !found.isEmpty else { return } // 프로그램을 켤 때마다 하는 일이라, 지운 것이 있을 때만 다시 살핀다.
        for link in found {
            try fm.removeItem(at: link.url)
            if !link.relative.hasPrefix("dosdevices/") {
                try fm.createDirectory(at: link.url, withIntermediateDirectories: false)
            }
        }
        let left = outsideLinks(in: prefix, shared: shared)
        guard left.isEmpty else { throw RunnerError.notIsolated(left) }
    }

    private static func links(in prefix: URL, shared: URL) -> [(url: URL, relative: String)] {
        let fm = FileManager.default
        let root = prefix.resolvingSymlinksInPath().path
        let open = MacShare.realPath(of: shared)
        var found: [(URL, String)] = []
        for area in ["dosdevices", "drive_c/users"] {
            let base = root + "/" + area
            // 이 열거자는 링크를 따라 들어가지 않는다.
            guard let items = fm.enumerator(atPath: base) else { continue }
            for case let item as String in items {
                let path = base + "/" + item
                guard let target = try? fm.destinationOfSymbolicLink(atPath: path) else { continue }
                // 바탕화면의 공유 폴더 링크 하나만 남긴다. 가리키는 곳이 다르면 끊는다.
                if let open, target == open, item.precomposedStringWithCanonicalMapping.hasSuffix("/Desktop/" + MacShare.folderName) { continue }
                let parent = URL(filePath: path).deletingLastPathComponent()
                let resolved = URL(filePath: target, relativeTo: parent).resolvingSymlinksInPath().path
                if resolved != root, !resolved.hasPrefix(root + "/") {
                    found.append((URL(filePath: path), area + "/" + item))
                }
            }
        }
        return found
    }

    private static func quoted(_ path: String) -> String {
        "\"" + path.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// 규칙은 링크를 모두 푼 경로와 견준다. Foundation은 /private/var를 /var로 바꾸므로 realpath를 쓴다. 보틀을 처음 만들 때는 폴더가 아직 없다.
    private static func real(_ url: URL) -> String {
        if let path = realpath(url.path, nil) { defer { free(path) }; return String(cString: path) }
        return url.path == "/" ? "/" : real(url.deletingLastPathComponent()) + "/" + url.lastPathComponent
    }

    /// 받은 파일 표시는 앱만 달고 지운다. 윈도우 프로그램이 이미 허락받은 모양의 표시를 달거나 있던 표시를 떼면 macOS가 묻지 않는다.
    private static let keepsMark = #"(deny file-write-xattr (xattr "com.apple.quarantine"))"#

    /// 압축을 푸는 bsdtar의 규칙. 압축 파일이 bsdtar의 잘못을 노려도 그 파일을 읽고 푸는 폴더에 쓰는 것밖에 못 한다.
    static func unpackProfile(file: URL, into folder: URL, home: String = NSHomeDirectory()) -> String {
        """
        (version 1)
        (allow default)
        (deny network*)
        (deny mach-lookup)
        (deny lsopen)
        (deny appleevent-send)
        (deny job-creation)
        (deny process-fork)
        (deny process-exec*)
        (allow process-exec (literal "/usr/bin/bsdtar"))
        (deny file-write*)
        (deny file-read* (subpath "/Volumes") (subpath \(quoted(real(URL(filePath: home))))))
        (allow file-read-metadata)
        (allow file-read* (literal \(quoted(real(file)))))
        (allow file-write* (literal "/dev/null"))
        (allow file-read* file-write* (subpath \(quoted(real(folder)))))
        \(keepsMark)
        """
    }

    /// sandbox-exec 규칙. 뒤에 나온 규칙이 앞의 규칙보다 우선한다.
    static func sandboxProfile(prefix: URL, engine: URL, home: String = NSHomeDirectory(), shared: URL = MacShare.macFolder) -> String {
        let bottle = real(prefix), home = real(URL(filePath: home))
        // Metal과 DXMT가 번역한 셰이더를 두는 곳. 막으면 게임을 켤 때마다 다시 번역해 끊긴다.
        var folder = [CChar](repeating: 0, count: Int(PATH_MAX))
        confstr(_CS_DARWIN_USER_CACHE_DIR, &folder, folder.count)
        let cache = real(URL(filePath: String(decoding: folder.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)))
        // Wine이 글꼴과 키보드를 읽는 데 필요한 곳. 맥 앱들의 설정과 캐시에는 주소나 최근 파일이 있어 열지 않는다.
        let library = ["Fonts", "Keyboard Layouts", "Input Methods", "Keyboard"]
            .map { "(subpath \(quoted(home + "/Library/" + $0)))" }.joined(separator: " ")
        // 쓰기는 모두 막고 보틀과 Wine의 임시 자리만 연다. 하나씩 막으면 Homebrew나 응용 프로그램처럼 사용자가 쓸 수 있는 폴더가 빠진다.
        // 맥의 앱이나 백그라운드 작업을 대신 켜면 규칙 밖에서 돌므로 그것도 막는다.
        // 공유 폴더 하나만 읽고 쓰게 한다. 폴더 자체를 지우거나 링크로 바꿔 다른 맥 폴더를 가리키게 하지는 못한다.
        let share = MacShare.realPath(of: shared).map {
            "(allow file-read* file-write* (subpath \(quoted($0))))\n(deny file-write-create file-write-unlink (literal \(quoted($0))))"
        } ?? ""
        return """
        (version 1)
        (allow default)
        (deny mach-lookup (global-name "com.apple.DiskArbitration.diskarbitrationd"))
        (deny lsopen)
        (deny appleevent-send)
        (deny job-creation)
        (deny file-write*)
        (deny file-read* (subpath "/Volumes") (subpath \(quoted(home))))
        (allow file-read-metadata (subpath \(quoted(home))))
        (allow file-read* \(library) (subpath \(quoted(real(engine)))))
        (deny user-preference-read user-preference-write)
        (allow user-preference-read (preference-domain "kCFPreferencesAnyApplication" "org.winehq.wine" "com.apple.HIToolbox" "com.apple.inputsources"
            "com.apple.symbolichotkeys" "com.apple.universalaccess" "com.apple.GameController"))
        (allow file-write* (subpath "/dev") (subpath "/private/tmp/.wine-\(getuid())") (subpath \(quoted(cache + "/org.winehq.wine")))
            (subpath \(quoted(cache + "/dxmt"))))
        (allow file-read* file-write* (subpath \(quoted(bottle))))
        \(share)
        \(keepsMark)
        """
    }
}
