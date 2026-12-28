import Foundation

/// 윈도우 프로그램이 인터넷 주소를 열 때 Wine은 맥의 브라우저를 연다. 윈도우 화면에서는 가려져 보이지 않으므로,
/// 주소를 보틀 안의 파일에 적게 하고 이 앱이 읽어 인터넷 창으로 연다.
public enum WebLinks {
    /// Wine의 winebrowser가 실행할 명령. 주소는 마지막 인자($0)로 붙는다. 쉼표를 쓰면 여러 명령으로 나뉜다.
    static let receiver = #"/bin/sh -c "printf '%s\n' \"$0\" >> \"$WINEPREFIX/drive_c/winrunner/links\"""#

    /// 새로 온 주소를 읽고 비운다. 한꺼번에 많이 와도 마지막 다섯 개만 연다.
    public static func take(from bottle: Bottle) -> [URL] {
        let file = bottle.prefix.appending(path: "drive_c/winrunner/links"), taken = file.appendingPathExtension("taken")
        guard rename(file.path, taken.path) == 0 else { return [] }
        defer { try? FileManager.default.removeItem(at: taken) }
        let text = (try? String(contentsOf: taken, encoding: .utf8)) ?? ""
        return text.split(whereSeparator: \.isNewline).compactMap { URL(string: String($0)) }
            .filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }.suffix(5)
    }
}
