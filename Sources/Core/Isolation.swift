import Foundation

/// 윈도우 프로그램에서 맥의 개인 폴더로 가는 길을 막는다.
///
/// Wine은 z: 드라이브로 맥 전체를, 사용자 폴더의 링크로 문서와 다운로드 등을 연다. 링크를 지워도
/// 연결된 USB 디스크는 실행할 때마다 다시 d:로 붙고, \\?\unix 경로로 맥 파일을 직접 열 수도 있다.
/// 그래서 링크를 끊고, macOS 샌드박스로 한 번 더 막는다. 그래도 완전한 격리는 아니다.
public enum Isolation {
    /// 보틀 밖을 가리키는 링크의 경로(보틀 기준). 비어 있으면 연결이 꺼진 상태다.
    public static func outsideLinks(in prefix: URL) -> [String] {
        links(in: prefix).map(\.relative).sorted()
    }

    /// 드라이브 링크는 지우고, 사용자 폴더 링크는 보틀 안의 빈 폴더로 바꾼다.
    static func disconnect(prefix: URL) throws {
        let fm = FileManager.default
        for link in links(in: prefix) {
            try fm.removeItem(at: link.url)
            if !link.relative.hasPrefix("dosdevices/") {
                try fm.createDirectory(at: link.url, withIntermediateDirectories: false)
            }
        }
        let left = outsideLinks(in: prefix)
        guard left.isEmpty else { throw RunnerError.notIsolated(left) }
    }

    private static func links(in prefix: URL) -> [(url: URL, relative: String)] {
        let fm = FileManager.default
        let root = prefix.resolvingSymlinksInPath().path
        var found: [(URL, String)] = []
        for area in ["dosdevices", "drive_c/users"] {
            let base = root + "/" + area
            // 이 열거자는 링크를 따라 들어가지 않는다.
            guard let items = fm.enumerator(atPath: base) else { continue }
            for case let item as String in items {
                let path = base + "/" + item
                guard let target = try? fm.destinationOfSymbolicLink(atPath: path) else { continue }
                let parent = URL(filePath: path).deletingLastPathComponent()
                let resolved = URL(filePath: target, relativeTo: parent).resolvingSymlinksInPath().path
                if resolved != root, !resolved.hasPrefix(root + "/") {
                    found.append((URL(filePath: path), area + "/" + item))
                }
            }
        }
        return found
    }

    /// sandbox-exec 규칙. 뒤에 나온 규칙이 앞의 규칙보다 우선한다.
    static func sandboxProfile(prefix: URL, engine: URL, home: String = NSHomeDirectory()) -> String {
        func quoted(_ path: String) -> String {
            "\"" + path.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let home = URL(filePath: home).resolvingSymlinksInPath().path
        // Wine이 글꼴, 키보드, 화면 설정을 읽는 데 필요한 곳
        let library = ["Fonts", "Preferences", "Keyboard Layouts", "Input Methods", "Keyboard", "Caches"]
            .map { "(subpath \(quoted(home + "/Library/" + $0)))" }.joined(separator: " ")
        return """
        (version 1)
        (allow default)
        (deny mach-lookup (global-name "com.apple.DiskArbitration.diskarbitrationd"))
        (deny file-read* file-write* (subpath "/Volumes") (subpath \(quoted(home))))
        (allow file-read-metadata (subpath \(quoted(home))))
        (allow file-read* \(library) (subpath \(quoted(engine.resolvingSymlinksInPath().path))))
        (allow file-read* file-write* (subpath \(quoted(prefix.resolvingSymlinksInPath().path))))
        """
    }
}
