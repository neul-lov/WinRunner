import Foundation

/// 시작 메뉴나 바탕화면에서 실행할 수 있는 항목
public struct BottleProgram: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable { case notepad, wordpad, files, minesweeper, tasks, control
        case settings, terminal, registry, browser, steam, installed, viewer
    }

    public let name: String
    public let kind: Kind
    public let command: String
    public let arguments: [String]
    /// 아이콘이 들어 있는 윈도우 파일 경로와 순서
    public var iconPath: String?
    public var iconIndex = 0
    /// 바로가기가 가리키는 실행 파일
    public var target: String?
    public var id: String { ([command] + arguments).joined(separator: "\u{1}") }
    /// 프로그램이 아니라, 윈도우가 여는 프로그램을 골라야 하는 파일인지
    public var isDocument: Bool {
        guard command == "start.exe", let type = name.split(separator: ".", omittingEmptySubsequences: false).dropFirst().last?.lowercased(), !type.isEmpty else { return false }
        return !["exe", "com", "bat", "cmd", "msi", "lnk", "url"].contains(type)
    }

    public init(name: String, kind: Kind, command: String, arguments: [String], iconPath: String? = nil, iconIndex: Int = 0) {
        self.name = name
        self.kind = kind
        self.command = command
        self.arguments = arguments
        self.iconPath = iconPath
        self.iconIndex = iconIndex
    }

    /// 파일을 두 번 눌렀을 때처럼 연다. 실행 파일이 아니면 윈도우가 정한 프로그램으로 열린다.
    public init(file: URL, in files: BottleFiles) {
        let path = files.windowsPath(file), type = file.pathExtension.lowercased()
        let name = ["exe", "lnk", "url"].contains(type) ? file.deletingPathExtension().lastPathComponent : file.lastPathComponent
        // 윈도우의 start와 달리 Wine의 start는 앞에 빈 창 제목을 넣으면 실패한다. 경로만 넘긴다.
        self.init(name: name, kind: .installed, command: type == "exe" ? path : "start.exe", arguments: type == "exe" ? [] : [path])
        switch type {
        case "exe", "ico": iconPath = path
        case "lnk", "url":
            let shortcut = (try? Data(contentsOf: file)).flatMap { type == "lnk" ? Shortcut(lnk: $0) : Shortcut(url: $0) }, icon = shortcut?.icon
            target = shortcut?.target
            iconPath = icon?.path
            iconIndex = icon?.index ?? 0
        default: break
        }
    }

    func named(_ name: String) -> BottleProgram {
        var copy = BottleProgram(name: name, kind: kind, command: command, arguments: arguments, iconPath: iconPath, iconIndex: iconIndex)
        copy.target = target
        return copy
    }

    /// 이 실행 파일의 창이 이 프로그램의 것인지. 작업 표시줄에서 고정한 단추와 열린 창을 하나로 묶는다.
    public func owns(executable: String) -> Bool {
        let app = executable.lowercased(), own = (target ?? command).lowercased()
        // 스팀의 창은 화면을 그리는 다른 프로그램이 띄운다.
        if own.hasSuffix("\\steam.exe") { return app == own || app.split(separator: "\\").last?.hasPrefix("steamwebhelper") == true }
        guard own != "start.exe", own != Self.shell else { return false }
        return app == own || app.hasSuffix("\\" + own)
    }

    /// 실행 창에 적은 글을 프로그램과 인자로 나눈다. 빈칸이 든 경로는 따옴표가 없어도 파일이 있으면 통째로 본다.
    public static func command(typed text: String, exists: (String) -> Bool) -> (program: String, arguments: [String]) {
        if exists(text) { return (text, []) }
        var words: [String] = [], word = "", quoted = false, started = false
        for c in text {
            if c == "\"" { quoted.toggle(); started = true }
            else if c == " ", !quoted { if started { words.append(word) }; word = ""; started = false }
            else { word.append(c); started = true }
        }
        if started { words.append(word) }
        return (words.first ?? text, Array(words.dropFirst()))
    }

    /// 시작 메뉴에서 찾는 말에 맞는지. 진짜 윈도우의 영어 이름으로 찾아도 나온다.
    public func matches(_ text: String) -> Bool {
        if name.localizedCaseInsensitiveContains(text) { return true }
        let other: [Kind: String] = [.notepad: "notepad", .wordpad: "wordpad", .files: "explorer 내 컴퓨터 내 pc", .minesweeper: "minesweeper", .tasks: "taskmgr task manager", .control: "control panel",
                                     .settings: "settings", .terminal: "cmd command prompt 터미널", .registry: "regedit registry", .browser: "browser internet 브라우저 웹"]
        return kind != .installed && other[kind]?.contains(text.lowercased()) == true
    }

    /// Wine에 들어 있는 프로그램
    public static let builtIn: [BottleProgram] = [
        .init(name: "인터넷", kind: .browser, command: BottleProgram.shell, arguments: ["browser"]),
        .init(name: "메모장", kind: .notepad, command: "notepad.exe", arguments: []),
        .init(name: "파일 탐색기", kind: .files, command: BottleProgram.shell, arguments: ["explorer"]),
        .init(name: "워드패드", kind: .wordpad,
              command: "C:\\Program Files\\Windows NT\\Accessories\\wordpad.exe", arguments: []),
        .init(name: "지뢰 찾기", kind: .minesweeper, command: "winemine.exe", arguments: []),
        .init(name: "작업 관리자", kind: .tasks, command: BottleProgram.shell, arguments: ["tasks"]),
        .init(name: "제어판", kind: .control, command: "control.exe", arguments: []),
        .init(name: "설정", kind: .settings, command: BottleProgram.shell, arguments: ["settings"]),
        .init(name: "명령 프롬프트", kind: .terminal, command: "wineconsole.exe", arguments: ["cmd.exe"]),
        .init(name: "레지스트리 편집기", kind: .registry, command: "regedit.exe", arguments: []),
    ]

    /// 스팀이 없는 보틀의 바탕화면과 시작 메뉴에 나온다.
    public static let steamInstall = BottleProgram(name: "Steam 설치", kind: .steam, command: shell, arguments: ["steam"])

    /// 작업 표시줄에 늘 있어 떼어 낼 수 없는 것
    public var staysOnTaskbar: Bool { kind == .files || kind == .browser }

    /// Wine이 아니라 이 앱이 직접 여는 창. 뒤의 인자가 어떤 창인지 정한다.
    public static let shell = "winrunner-shell"
}

/// 시작 메뉴에 등록된, 보틀에 설치된 프로그램
public struct ProgramCatalog: Equatable, Sendable {
    public var installed: [BottleProgram] = []

    public init() {}

    public init(bottle: Bottle) {
        let files = BottleFiles(bottle: bottle)
        let menus = ["ProgramData"] + files.users.map { "users/\($0)/AppData/Roaming" }
        var found: [(program: BottleProgram, folder: String)] = [], seen = Set<String>()
        for menu in menus {
            let folder = files.drive.appending(path: menu + "/Microsoft/Windows/Start Menu/Programs")
            guard let items = FileManager.default.enumerator(atPath: folder.path) else { continue }
            for case let item as String in items where ["lnk", "url"].contains(URL(filePath: item).pathExtension.lowercased()) {
                let file = folder.appending(path: item), program = BottleProgram(file: file, in: files)
                // 모든 사용자용과 내 메뉴에 똑같은 바로가기가 함께 있으면 하나만 보인다.
                let place = (try? Data(contentsOf: file)).flatMap { item.lowercased().hasSuffix("lnk") ? Shortcut(lnk: $0) : Shortcut(url: $0) }?.place ?? program.id
                if seen.insert(program.name + "\u{1}" + place).inserted { found.append((program, URL(filePath: "/" + item).deletingLastPathComponent().lastPathComponent)) }
            }
        }
        // 이름은 같은데 다른 것을 여는 바로가기는 폴더 이름을 붙여 모두 보인다. 그래도 같으면 번호를 붙인다.
        let count = Dictionary(found.map { ($0.program.name, 1) }, uniquingKeysWith: +)
        var used = Set(count.filter { $0.value == 1 }.keys)
        for (program, folder) in found {
            var name = program.name
            if count[name]! > 1 {
                let base = ["", "/", name].contains(folder) ? name : "\(name) (\(folder))"
                name = base
                var number = 2
                while used.contains(name) { name = "\(base) \(number)"; number += 1 }
                used.insert(name)
            }
            installed.append(program.named(name))
        }
        installed.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// 바로가기 파일에서 아이콘 위치만 읽는다. 실행은 Wine에 맡긴다.
struct Shortcut: Equatable {
    var icon: Icon?
    var target: String?
    /// 무엇을 여는지. 같은 이름의 바로가기가 같은 것인지 볼 때 쓴다.
    var place: String?
    struct Icon: Equatable { var path: String; var index: Int }

    /// 인터넷 바로가기. 스팀 게임의 바탕화면 아이콘이 이 형식이다.
    init?(url data: Data) {
        var values: [String: String] = [:]
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 { values[pair[0].lowercased()] = pair[1] }
        }
        guard let url = values["url"] else { return nil }
        place = url
        icon = values["iconfile"].map { Icon(path: $0, index: values["iconindex"].flatMap(Int.init) ?? 0) }
    }

    /// 형식: Microsoft가 공개한 MS-SHLLINK 문서
    init?(lnk data: Data) {
        let bytes = [UInt8](data)
        func number(_ at: Int, _ size: Int) -> Int? {
            guard at >= 0, at + size <= bytes.count else { return nil }
            return (0..<size).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) }
        }
        guard number(0, 4) == 0x4C, let flags = number(0x14, 4), let rawIndex = number(0x38, 4) else { return nil }
        var at = 0x4C, target: String?
        if flags & 1 != 0 {
            guard let size = number(at, 2) else { return nil }
            at += 2 + size
        }
        if flags & 2 != 0 {
            guard let size = number(at, 4), let header = number(at + 4, 4) else { return nil }
            if header >= 0x24, let offset = number(at + 28, 4), offset > 0 {
                var units: [UInt16] = [], p = at + offset
                while let unit = number(p, 2), unit != 0 { units.append(UInt16(unit)); p += 2 }
                target = String(decoding: units, as: UTF16.self)
            } else if let offset = number(at + 16, 4), offset > 0, at + offset < bytes.count {
                target = Self.text(Array(bytes[(at + offset)...].prefix { $0 != 0 }))
            }
            at += size
        }
        var strings: [Int: String] = [:]
        for bit in 2...6 where flags & (1 << bit) != 0 {
            guard let count = number(at, 2) else { return nil }
            let width = flags & 0x80 != 0 ? 2 : 1, end = at + 2 + count * width
            guard end <= bytes.count else { return nil }
            let raw = Array(bytes[(at + 2)..<end])
            strings[bit] = width == 1 ? Self.text(raw)
                : String(decoding: stride(from: 0, to: raw.count, by: 2).map { UInt16(raw[$0]) | UInt16(raw[$0 + 1]) << 8 }, as: UTF16.self)
            at = end
        }
        self.target = target.flatMap { $0.isEmpty ? nil : $0 }
        place = self.target.map { ($0 + "\u{1}" + (strings[5] ?? "")).lowercased() }
        if let path = strings[6] ?? target, !path.isEmpty {
            icon = Icon(path: path, index: strings[6] == nil ? 0 : Int(Int32(truncatingIfNeeded: rawIndex)))
        }
    }

    private static func text(_ bytes: [UInt8]) -> String {
        let cp949 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
        return String(bytes: bytes, encoding: cp949) ?? String(decoding: bytes, as: UTF8.self)
    }
}
