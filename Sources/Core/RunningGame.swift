import Foundation

/// 지금 하는 스팀 게임
public struct RunningGame: Equatable, Sendable {
    public let name: String
    public let pid: Int32
    public let start: Date
}

extension WineRunner {
    /// 이 윈도우에서 켜진 스팀 게임. 여러 개면 나중에 켠 것이다. 스팀 게임이 아닌 프로그램은 알리지 않으려고 보지 않는다.
    public func runningGame() -> RunningGame? {
        var found: RunningGame?
        for pid in Leftovers.find(engine: engine.directory, bottle: bottle.directory) {
            guard let path = Leftovers.program(of: pid), let place = SteamLibrary.place(of: path),
                  let start = Leftovers.startDate(of: pid), start > found?.start ?? .distantPast,
                  let name = SteamLibrary.name(steamapps: place.steamapps, folder: place.game, files: BottleFiles(bottle: bottle)) else { continue }
            found = RunningGame(name: name, pid: pid, start: start)
        }
        return found
    }
}

/// 스팀이 게임마다 두는 appmanifest 파일에서 게임 이름을 읽는다. 고치지 않는다.
enum SteamLibrary {
    /// 게임을 끈 뒤에도 남을 수 있는 오류 보고, 보안, 설치 프로그램
    private static let helpers = ["crash", "anticheat", "battleye", "beservice", "blackcipher", "ngservice", "redist", "setup", "install"]

    /// C:\...\steamapps\common\게임\...\프로그램.exe 에서 앞부분과 게임 폴더 이름. 게임이 아니면 nil
    static func place(of path: String) -> (steamapps: String, game: String)? {
        guard let range = path.range(of: "\\steamapps\\common\\", options: .caseInsensitive) else { return nil }
        let parts = path[range.upperBound...].split(separator: "\\")
        guard parts.count > 1, let program = parts.last?.lowercased(), program.hasSuffix(".exe"),
              !helpers.contains(where: program.contains) else { return nil }
        return (path[..<range.lowerBound] + "\\steamapps", String(parts[0]))
    }

    static func name(steamapps: String, folder: String, files: BottleFiles) -> String? {
        guard let library = files.folder(at: steamapps),
              let names = try? FileManager.default.contentsOfDirectory(atPath: library.path) else { return nil }
        for file in names where file.hasPrefix("appmanifest_") && file.hasSuffix(".acf") && file != "appmanifest_228980.acf" { // 스팀 공용 파일
            guard let text = try? String(contentsOf: library.appending(path: file), encoding: .utf8),
                  value("installdir", in: text)?.caseInsensitiveCompare(folder) == .orderedSame else { continue }
            return value("name", in: text)
        }
        return nil
    }

    static func value(_ key: String, in manifest: String) -> String? {
        for line in manifest.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false)
            if parts.count >= 5, parts[1] == key, !parts[3].isEmpty { return String(parts[3]) }
        }
        return nil
    }
}
