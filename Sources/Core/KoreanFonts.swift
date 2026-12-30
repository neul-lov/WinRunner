import Foundation

/// 윈도우 한글 글꼴(굴림, 맑은 고딕 등)이 없어 메뉴의 한글이 네모로 나오는 것을 막는다.
/// 글꼴을 복사하지 않고 맥에 있는 Apple SD 산돌고딕 Neo로 연결만 한다.
/// 굴림이 연결되면 Wine이 Tahoma 같은 화면 글꼴에 없는 한글도 굴림에서 가져온다.
enum KoreanFonts {
    private static let families = ["Gulim", "GulimChe", "Dotum", "DotumChe", "Batang", "BatangChe",
                                   "Gungsuh", "GungsuhChe", "Malgun Gothic"]

    static var registryFile: String {
        """
        Windows Registry Editor Version 5.00

        [HKEY_CURRENT_USER\\Software\\Wine\\Fonts\\Replacements]
        \(families.map { "\"\($0)\"=\"Apple SD Gothic Neo\"" }.joined(separator: "\n"))

        """.replacingOccurrences(of: "\n", with: "\r\n")
    }

    /// 맥 글꼴 폴더로 가는 링크. 엔진(engine/ntdll-font-paths.patch)이 맥 글꼴의 위치를 이 링크를 지나는 윈도우 경로로 알려 준다.
    /// 없으면 화면을 WPF로 만든 프로그램이 글자를 그리다 죽는다. 이 폴더들은 읽기만 할 수 있고 개인 파일이 없다.
    static func linkSystemFonts(prefix: URL, engine data: URL) {
        let fm = FileManager.default, folder = prefix.appending(path: "drive_c/windows/Fonts")
        guard fm.fileExists(atPath: folder.path) else { return }
        for (name, target) in [("mac", "/System/Library/Fonts"), ("mac-assets", "/System/Library/AssetsV2"),
                               ("mac-shared", "/Library/Fonts"),
                               // 창 단추 모양과 기호가 든 Wine의 글꼴. 엔진을 바꾸면 위치도 바뀐다.
                               ("marlett.ttf", data.appending(path: "fonts/marlett.ttf").path),
                               ("symbol.ttf", data.appending(path: "fonts/symbol.ttf").path),
                               ("TwemojiMozilla.ttf", data.appending(path: "fonts/TwemojiMozilla.ttf").path)] {
            let link = folder.appending(path: name).path
            if let old = try? fm.destinationOfSymbolicLink(atPath: link) {
                if old == target { continue }
                try? fm.removeItem(atPath: link)
            }
            try? fm.createSymbolicLink(atPath: link, withDestinationPath: target)
        }
    }

    /// 유니티 게임은 Wine이 아는 글꼴을 쓰지 않고 C:\\Windows\\Fonts의 파일을 직접 찾는다. 비어 있으면 글자가 아예 나오지 않는다(블루 아카이브 약관 창).
    /// 유니티가 기본으로 찾는 Arial과, 한글이 든 Arial Unicode MS를 맥에 있는 파일로 연결한다. 같은 이름이 이미 있으면 건드리지 않는다.
    static func linkFiles(prefix: URL, from source: String = "/System/Library/Fonts/Supplemental/") {
        let fm = FileManager.default
        let folder = prefix.appending(path: "drive_c/windows/Fonts")
        guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return }
        let existing = Set(names.map { $0.lowercased() })
        for (name, file) in [("arial.ttf", "Arial.ttf"), ("ARIALUNI.TTF", "Arial Unicode.ttf")]
        where !existing.contains(name.lowercased()) && fm.fileExists(atPath: source + file) {
            try? fm.createSymbolicLink(atPath: folder.appending(path: name).path, withDestinationPath: source + file)
        }
    }
}
