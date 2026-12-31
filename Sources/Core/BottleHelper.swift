import CoreGraphics
import Foundation

/// 보틀 안에 열려 있는 윈도우 프로그램 창 하나
public struct BottleWindow: Equatable, Sendable, Identifiable {
    /// 윈도우의 창 번호(HWND)
    public let id: Int
    public let title: String
    public let executable: String
    public let frame: CGRect
    public let isFocused: Bool
    public let isMinimized: Bool
    public let isMaximized: Bool
    public let hasCaption: Bool
    public let canMinimize: Bool
    public let canMaximize: Bool
    public let canResize: Bool
    /// 다른 창에 딸린 대화 상자. 작업 표시줄에는 나오지 않는다.
    public let isDialog: Bool
    /// 알림처럼 떠도 초점을 옮기지 않는 창
    public let isQuiet: Bool

    /// 제목 말고는 달라진 것이 없는지
    public func isSame(exceptTitle other: BottleWindow) -> Bool {
        id == other.id && frame == other.frame && isFocused == other.isFocused && isMinimized == other.isMinimized && isMaximized == other.isMaximized
            && hasCaption == other.hasCaption && canMinimize == other.canMinimize && canMaximize == other.canMaximize && canResize == other.canResize
            && isDialog == other.isDialog && isQuiet == other.isQuiet && executable == other.executable
    }

    /// 도우미가 보낸 한 줄을 읽는다. 형식은 Helper/helper.c에 있다.
    init?(line: String) {
        let f = line.split(separator: "\t", maxSplits: 8, omittingEmptySubsequences: false).map(String.init)
        guard f.count == 9, f[0] == "W", let id = Int(f[1]),
              let x = Int(f[3]), let y = Int(f[4]), let w = Int(f[5]), let h = Int(f[6]) else { return nil }
        self.id = id
        isFocused = f[2].contains("f")
        isMinimized = f[2].contains("m")
        isMaximized = f[2].contains("x")
        hasCaption = f[2].contains("c")
        canMinimize = f[2].contains("n")
        canMaximize = f[2].contains("z")
        canResize = f[2].contains("s")
        isDialog = f[2].contains("o")
        isQuiet = f[2].contains("q")
        frame = CGRect(x: x, y: y, width: w, height: h)
        executable = f[7]
        title = f[8]
    }
}

/// 도우미가 뽑아 준 정사각형 아이콘. 픽셀은 BGRA 순서다.
public struct BottleIcon: Equatable, Sendable {
    public let side: Int
    public let pixels: Data

    init?(side: Int, hex: Substring) {
        let digits = Array(hex.utf8)
        guard side > 0, digits.count == side * side * 8 else { return nil }
        func value(_ c: UInt8) -> UInt8 { c >= 97 ? c - 87 : c - 48 }
        self.side = side
        pixels = Data(stride(from: 0, to: digits.count, by: 2).map { value(digits[$0]) &* 16 &+ value(digits[$0 + 1]) })
    }
}

/// 창을 숨기고 작업 표시줄 오른쪽(트레이)에 아이콘만 남긴 프로그램
public struct TrayIcon: Equatable, Sendable, Identifiable {
    /// 아이콘을 가진 창과, 그 프로그램 안에서의 번호
    public struct ID: Hashable, Sendable { let window: Int, icon: UInt32 }
    public let id: ID
    let message: Int, version: Int
    public let executable: String
    /// 프로그램이 붙인 이름. 여러 줄이면 첫 줄만, 없으면 실행 파일 이름
    public let name: String

    init?(line: String) {
        let f = line.split(separator: "\t", maxSplits: 6, omittingEmptySubsequences: false).map(String.init)
        guard f.count == 7, f[0] == "T", let window = Int(f[1]), let icon = UInt32(f[2]), let message = Int(f[3]), let version = Int(f[4]) else { return nil }
        id = ID(window: window, icon: icon)
        self.message = message
        self.version = version
        executable = f[5]
        let tip = f[6].trimmingCharacters(in: .whitespaces)
        name = tip.isEmpty ? WineRunner.fileName(f[5]) : tip
    }
}

public enum HelperMessage: Equatable, Sendable {
    /// 앞에 있는 창부터
    case windows([BottleWindow])
    case icon(request: Int, BottleIcon?)
    case tray([TrayIcon])
    case trayImage(TrayIcon.ID, BottleIcon)
    /// 5초 넘게 답이 없는 창. watch를 켠 동안 1초마다 온다.
    case hung(Set<BottleWindow.ID>)
}

/// 조각으로 들어오는 도우미 출력을 모아 완성된 것만 돌려준다.
struct HelperParser {
    private var buffer = Data()
    private var pending: [BottleWindow] = []
    private var tray: [TrayIcon] = []

    mutating func feed(_ data: Data) -> [HelperMessage] {
        var messages: [HelperMessage] = []
        buffer.append(data)
        guard let last = buffer.lastIndex(of: UInt8(ascii: "\n")) else { return [] }
        let complete = buffer[buffer.startIndex..<last]
        buffer = Data(buffer[(last + 1)...])
        for bytes in complete.split(separator: UInt8(ascii: "\n")) {
            let line = String(decoding: bytes, as: UTF8.self)
            if line == "END" {
                messages.append(.windows(pending))
                pending = []
            } else if line.hasPrefix("I\t") {
                let f = line.split(separator: "\t", omittingEmptySubsequences: false)
                guard f.count == 4, let request = Int(f[1]), let side = Int(f[2]) else { continue }
                messages.append(.icon(request: request, BottleIcon(side: side, hex: f[3])))
            } else if line == "H" || line.hasPrefix("H\t") {
                messages.append(.hung(Set(line.split(separator: "\t").dropFirst().compactMap { Int($0) })))
            } else if line == "TEND" {
                messages.append(.tray(tray))
                tray = []
            } else if line.hasPrefix("J\t") {
                let f = line.split(separator: "\t", omittingEmptySubsequences: false)
                guard f.count == 5, let window = Int(f[1]), let id = UInt32(f[2]), let side = Int(f[3]), let icon = BottleIcon(side: side, hex: f[4]) else { continue }
                messages.append(.trayImage(.init(window: window, icon: id), icon))
            } else if let icon = TrayIcon(line: line) {
                tray.append(icon)
            } else if let window = BottleWindow(line: line) {
                pending.append(window)
            }
        }
        return messages
    }
}

/// 보틀 안에서 도는 작은 윈도우 프로그램(Helper/helper.c)과 주고받는다.
public final class BottleHelper: Sendable {
    public enum Command: Sendable {
        case activate(BottleWindow.ID), minimize(BottleWindow.ID), maximize(BottleWindow.ID)
        case restore(BottleWindow.ID), close(BottleWindow.ID)
        case move(BottleWindow.ID, CGPoint), place(BottleWindow.ID, CGRect)
        /// 실행 파일이나 .ico 안의 index번째 아이콘
        case icon(request: Int, index: Int, path: String)
        /// 최대화한 창이 남겨 둘 화면 아래쪽 높이
        case taskbar(Int)
        /// 트레이 아이콘을 누른 것처럼 알린다. 위치는 주 화면 왼쪽 위에서 잰다.
        case tray(TrayIcon.ID, right: Bool, clicks: Int, CGPoint)
        /// 앞서 돌던 도우미가 알던 아이콘을 새 도우미에 넘긴다.
        case adopt(TrayIcon)
        /// 창이 답하는지 살피기. 작업 관리자가 열려 있는 동안만 켠다.
        case watch(Bool)

        var line: String {
            switch self {
            case .activate(let id): "activate \(id)\n"
            case .minimize(let id): "minimize \(id)\n"
            case .close(let id): "close \(id)\n"
            case .maximize(let id): "maximize \(id)\n"
            case .restore(let id): "restore \(id)\n"
            case .move(let id, let p): "move \(id) \(Int(p.x)) \(Int(p.y))\n"
            case .place(let id, let r): "place \(id) \(Int(r.minX)) \(Int(r.minY)) \(Int(r.width)) \(Int(r.height))\n"
            case .icon(let request, let index, let path):
                "icon \(request) \(index) \(path.replacingOccurrences(of: "\n", with: ""))\n"
            case .adopt(let icon): "trayadd \(icon.id.window) \(icon.id.icon) \(icon.message) \(icon.version) \(icon.name)\n"
            case .watch(let on): "watch \(on ? 1 : 0)\n"
            case .taskbar(let height): "taskbar \(height)\n"
            case .tray(let id, let right, let clicks, let p): "tray \(id.window) \(id.icon) \(right ? 1 : 0) \(clicks) \(Int(p.x)) \(Int(p.y))\n"
            }
        }
    }

    private let input: FileHandle

    init(process: Process, onMessage: @escaping @Sendable (HelperMessage) -> Void,
         onExit: @escaping @Sendable () -> Void) throws {
        let input = Pipe(), output = Pipe()
        self.input = input.fileHandleForWriting
        process.standardInput = input
        process.standardOutput = output
        process.terminationHandler = { _ in onExit() }
        // 도우미가 먼저 끝난 뒤에 명령을 보내도 앱이 함께 죽지 않게 한다.
        _ = fcntl(self.input.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        let reader = output.fileHandleForReading
        Thread.detachNewThread {
            var parser = HelperParser()
            while true {
                let data = reader.availableData
                if data.isEmpty { break }
                parser.feed(data).forEach(onMessage)
            }
        }
    }

    public func send(_ command: Command) {
        try? input.write(contentsOf: Data(command.line.utf8))
    }

    /// 입력을 닫으면 도우미가 스스로 끝난다. 다른 프로그램은 그대로 있다.
    public func stop() { try? input.close() }
}

extension WineRunner {
    public func startHelper(onMessage: @escaping @Sendable (HelperMessage) -> Void,
                            onExit: @escaping @Sendable () -> Void) throws -> BottleHelper {
        try prepare()
        let folder = bottle.prefix.appending(path: "drive_c/winrunner")
        let file = folder.appending(path: "winrunner-helper.exe")
        guard let binary = Data(base64Encoded: HelperBinary.base64) else {
            throw RunnerError.commandFailed("보틀 도우미 준비", -1)
        }
        if (try? Data(contentsOf: file)) != binary {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try binary.write(to: file, options: .atomic)
        }
        return try BottleHelper(process: wineProcess(["C:\\winrunner\\winrunner-helper.exe"]),
                                onMessage: onMessage, onExit: onExit)
    }
}
