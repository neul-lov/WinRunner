import Foundation

/// 설치된 스팀 게임
public struct SteamGame: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    let folder: String
}

/// 지금 하는 스팀 게임
public struct RunningGame: Equatable, Sendable {
    public let name: String
    public let pid: Int32
    public let start: Date
    /// 스팀에 공개된 게임 표지의 주소. 없으면 디스코드 애플리케이션의 그림이 나온다.
    public var cover: String?
}

extension WineRunner {
    /// 이 윈도우에서 켜진 스팀 게임. 여러 개면 나중에 켠 것이다. 스팀 게임이 아닌 프로그램과 hidden에 있는 게임은 알리지 않으려고 보지 않는다.
    public func runningGame(hidden: Set<SteamGame.ID>) -> RunningGame? {
        var found: RunningGame?, cover: SteamGame.ID?
        for pid in Leftovers.find(engine: engine.directory, bottle: bottle.directory) {
            guard let path = Leftovers.windowsPath(of: pid, files: BottleFiles(bottle: bottle)), let place = SteamLibrary.place(of: path),
                  let start = Leftovers.startDate(of: pid), start > found?.start ?? .distantPast,
                  let game = SteamLibrary.games(steamapps: place.steamapps, files: BottleFiles(bottle: bottle))
                      .first(where: { $0.folder.caseInsensitiveCompare(place.game) == .orderedSame }), !hidden.contains(game.id) else { continue }
            found = RunningGame(name: game.name, pid: pid, start: start)
            cover = game.id
        }
        if let cover { found?.cover = SteamLibrary.cover(of: cover, files: BottleFiles(bottle: bottle)) }
        return found
    }

    /// 스팀의 기본 폴더에 설치된 게임, 이름 순서
    public func steamGames() -> [SteamGame] {
        SteamLibrary.games(steamapps: "C:\\Program Files (x86)\\Steam\\steamapps", files: BottleFiles(bottle: bottle)).sorted { $0.name < $1.name }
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

    static func games(steamapps: String, files: BottleFiles) -> [SteamGame] {
        guard let library = files.folder(at: steamapps),
              let names = try? FileManager.default.contentsOfDirectory(atPath: library.path) else { return [] }
        return names.compactMap { file in
            guard file.hasPrefix("appmanifest_"), file.hasSuffix(".acf"),
                  let text = try? String(contentsOf: library.appending(path: file), encoding: .utf8),
                  let id = value("appid", in: text), id != "228980", // 스팀 공용 파일
                  let name = value("name", in: text), let folder = value("installdir", in: text) else { return nil }
            return SteamGame(id: id, name: name, folder: folder)
        }
    }

    /// 스팀이 받아 둔 표지의 파일 이름으로 스팀 서버의 공개 주소를 만든다. 새 게임은 폴더 이름(해시)까지 같아야 열린다. 그림을 받거나 보내지는 않는다.
    static func cover(of id: SteamGame.ID, files: BottleFiles) -> String? {
        guard id.allSatisfy(\.isNumber), let cache = files.folder(at: "C:\\Program Files (x86)\\Steam\\appcache\\librarycache\\" + id),
              let found = FileManager.default.enumerator(atPath: cache.path) else { return nil }
        let paths = found.compactMap { $0 as? String }.filter { path in
            guard let name = path.split(separator: "/").last, name.hasSuffix(".jpg") || name.hasSuffix(".png") else { return false }
            return (name.hasPrefix("library_600x900") || name.hasPrefix("library_capsule"))
                && path.wholeMatch(of: /[A-Za-z0-9_.\/]+/) != nil && !path.contains("..")
        }
        return paths.min().map { "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/\(id)/\($0)" }
    }

    static func value(_ key: String, in manifest: String) -> String? {
        for line in manifest.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false)
            if parts.count >= 5, parts[1] == key, !parts[3].isEmpty { return String(parts[3]) }
        }
        return nil
    }
}
