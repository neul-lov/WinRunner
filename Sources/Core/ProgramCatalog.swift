import Foundation

/// 시작 메뉴나 바탕화면에서 실행할 수 있는 항목
public struct BottleProgram: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable { case notepad, wordpad, files, minesweeper, tasks, control, installed }

    public let name: String
    public let kind: Kind
    public let command: String
    public let arguments: [String]
    public var id: String { ([command] + arguments).joined(separator: "\u{1}") }

    /// Wine에 들어 있는 프로그램
    public static let builtIn: [BottleProgram] = [
        .init(name: "메모장", kind: .notepad, command: "notepad.exe", arguments: []),
        .init(name: "파일 탐색기", kind: .files, command: "explorer.exe", arguments: ["C:\\"]),
        .init(name: "워드패드", kind: .wordpad,
              command: "C:\\Program Files\\Windows NT\\Accessories\\wordpad.exe", arguments: []),
        .init(name: "지뢰 찾기", kind: .minesweeper, command: "winemine.exe", arguments: []),
        .init(name: "작업 관리자", kind: .tasks, command: "taskmgr.exe", arguments: []),
        .init(name: "제어판", kind: .control, command: "control.exe", arguments: []),
    ]
}

/// 보틀에 설치된 프로그램을 바로가기에서 찾는다.
public struct ProgramCatalog: Equatable, Sendable {
    public var desktop: [BottleProgram] = []
    public var installed: [BottleProgram] = []

    public init() {}

    public init(bottle: Bottle) {
        let drive = bottle.prefix.resolvingSymlinksInPath().appending(path: "drive_c")
        let users = ((try? FileManager.default.contentsOfDirectory(atPath: drive.path + "/users")) ?? [])
            .sorted().map { "users/" + $0 }
        desktop = users.flatMap { Self.scan($0 + "/Desktop", in: drive, types: ["lnk", "url", "exe"]) }
        let menus = ["ProgramData"] + users.map { $0 + "/AppData/Roaming" }
        installed = menus.flatMap {
            Self.scan($0 + "/Microsoft/Windows/Start Menu/Programs", in: drive, types: ["lnk", "url"], deep: true)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func scan(_ folder: String, in drive: URL, types: Set<String>, deep: Bool = false) -> [BottleProgram] {
        guard let items = FileManager.default.enumerator(atPath: drive.path + "/" + folder) else { return [] }
        var found: [BottleProgram] = []
        for case let item as String in items {
            if !deep { items.skipDescendants() }
            let file = URL(filePath: item)
            guard types.contains(file.pathExtension.lowercased()) else { continue }
            let path = "C:\\" + (folder + "/" + item).replacingOccurrences(of: "/", with: "\\")
            let name = file.deletingPathExtension().lastPathComponent
            // 윈도우의 start와 달리 Wine의 start는 앞에 빈 창 제목을 넣으면 실패한다. 경로만 넘긴다.
            found.append(file.pathExtension.lowercased() == "exe"
                ? .init(name: name, kind: .installed, command: path, arguments: [])
                : .init(name: name, kind: .installed, command: "start.exe", arguments: [path]))
        }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
