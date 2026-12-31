import Foundation

/// .NET Framework 프로그램을 돌리는 Wine Mono와, 프로그램 속 옛 인터넷 화면을 그리는 Wine Gecko를 보틀에서 찾을 수 있게 한다.
///
/// 둘은 엔진 폴더에 들어 있고 Wine은 z: 드라이브로 찾아간다. 보틀을 맥과 떼어 놓으려고 z:를 없앴으므로
/// 그대로 두면 .NET Framework 프로그램이 모두 "Wine Mono is not installed"로 바로 꺼진다.
/// 그래서 Wine이 보틀 안에서 찾는 자리에 복사한다. APFS 복제라 디스크를 더 쓰지 않는다.
enum SharedRuntimes {
    /// 엔진의 폴더 이름(판 번호 포함)과 보틀 안의 자리
    static func copies(engine data: URL, prefix: URL) -> [(from: URL, to: URL)] {
        let fm = FileManager.default, windows = prefix.appending(path: "drive_c/windows")
        func folders(_ kind: String) -> [URL] {
            ((try? fm.contentsOfDirectory(at: data.appending(path: kind), includingPropertiesForKeys: nil)) ?? [])
        }
        var found: [(URL, URL)] = []
        for from in folders("mono") where from.lastPathComponent.hasPrefix("wine-mono-") {
            found.append((from, windows.appending(path: "mono/mono-2.0")))
        }
        for from in folders("gecko") {
            // wine-gecko-2.47.4-x86_64
            let parts = from.lastPathComponent.split(separator: "-")
            guard parts.count == 4, parts[0] == "wine", parts[1] == "gecko" else { continue }
            found.append((from, windows.appending(path: "\(parts[3] == "x86" ? "syswow64" : "system32")/gecko/\(parts[2])/wine_gecko")))
        }
        return found
    }

    /// 새로 넣거나 바꾼 것이 있으면 true. 이미 같은 판이 있으면 아무것도 하지 않는다.
    /// 있던 것을 다른 판으로 바꾸는 일은 보틀이 꺼져 있을 때만 한다. 쓰고 있는 프로그램이 있으면 다음에 켤 때 바꾼다.
    @discardableResult
    static func install(engine data: URL, prefix: URL, isActive: () -> Bool = { false }) throws -> Bool {
        let fm = FileManager.default
        // 보틀을 만드는 중에는 아직 z:가 있고, Wine이 윈도우 폴더를 스스로 채운다.
        guard fm.fileExists(atPath: prefix.appending(path: "drive_c/windows/system32").path) else { return false }
        var changed = false
        for (from, to) in copies(engine: data, prefix: prefix) {
            let marker = to.deletingLastPathComponent().appending(path: "winrunner-\(to.lastPathComponent)")
            // build-engine.sh가 고친 것은 폴더 이름이 그대로라서, 고친 내용의 이름도 함께 적어야 이미 있는 보틀에도 들어간다.
            let fix = (try? String(contentsOf: from.appending(path: "winrunner-fix"), encoding: .utf8)) ?? ""
            let version = from.lastPathComponent + fix
            if (try? String(contentsOf: marker, encoding: .utf8)) == version { continue }
            // 표시가 없는데 폴더가 있으면 사용자가 직접 설치한 것이다.
            let isThere = fm.fileExists(atPath: to.path)
            if isThere, !fm.fileExists(atPath: marker.path) || isActive() { continue }
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            let part = to.deletingLastPathComponent().appending(path: "winrunner-\(UUID().uuidString.prefix(8))")
            let old = part.appendingPathExtension("old")
            defer { [part, old].forEach { try? fm.removeItem(at: $0) } }
            try fm.copyItem(at: from, to: part)
            if isThere { try fm.moveItem(at: to, to: old) }
            try fm.moveItem(at: part, to: to)
            try Data(version.utf8).write(to: marker, options: .atomic)
            changed = true
        }
        return changed
    }

    /// Gecko는 레지스트리에 적힌 곳에서만 찾는다. 64비트용과 32비트용이 다르다.
    static func registry(engine data: URL, prefix: URL) -> String {
        copies(engine: data, prefix: prefix).compactMap { _, to -> String? in
            let parts = to.path.split(separator: "/").suffix(4) // system32/gecko/2.47.4/wine_gecko
            guard parts.last == "wine_gecko", let system = parts.first else { return nil }
            let version = parts[parts.endIndex - 2]
            return """
            [HKEY_LOCAL_MACHINE\\Software\\\(system == "syswow64" ? "Wow6432Node\\" : "")Wine\\MSHTML\\\(version)]
            "GeckoPath"="C:\\\\windows\\\\\(system)\\\\gecko\\\\\(version)\\\\wine_gecko\\\\"

            """
        }.joined(separator: "\n")
    }
}
