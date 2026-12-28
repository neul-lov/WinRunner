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

    /// 도우미가 보낸 한 줄을 읽는다. 형식은 Helper/helper.c에 있다.
    init?(line: String) {
        let f = line.split(separator: "\t", maxSplits: 8, omittingEmptySubsequences: false).map(String.init)
        guard f.count == 9, f[0] == "W", let id = Int(f[1]),
              let x = Int(f[3]), let y = Int(f[4]), let w = Int(f[5]), let h = Int(f[6]) else { return nil }
        self.id = id
        isFocused = f[2].contains("f")
        isMinimized = f[2].contains("m")
        isMaximized = f[2].contains("x")
        frame = CGRect(x: x, y: y, width: w, height: h)
        executable = f[7]
        title = f[8]
    }
}

/// 조각으로 들어오는 도우미 출력을 모아 완성된 창 목록만 돌려준다.
struct WindowListParser {
    private var buffer = Data()
    private var pending: [BottleWindow] = []

    mutating func feed(_ data: Data) -> [BottleWindow]? {
        buffer.append(data)
        var latest: [BottleWindow]?
        while let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            buffer.removeSubrange(buffer.startIndex...end)
            if line == "END" {
                latest = pending
                pending = []
            } else if let window = BottleWindow(line: line) {
                pending.append(window)
            }
        }
        return latest
    }
}

/// 보틀 안에서 도는 작은 윈도우 프로그램(Helper/helper.c)과 주고받는다.
public final class BottleHelper: Sendable {
    public enum Command: Sendable {
        case activate(BottleWindow.ID), minimize(BottleWindow.ID), close(BottleWindow.ID)
        /// 최대화한 창이 남겨 둘 화면 아래쪽 높이
        case taskbar(Int)

        var line: String {
            switch self {
            case .activate(let id): "activate \(id)\n"
            case .minimize(let id): "minimize \(id)\n"
            case .close(let id): "close \(id)\n"
            case .taskbar(let height): "taskbar \(height)\n"
            }
        }
    }

    private let input: FileHandle

    init(process: Process, onWindows: @escaping @Sendable ([BottleWindow]) -> Void,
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
            var parser = WindowListParser()
            while true {
                let data = reader.availableData
                if data.isEmpty { break }
                if let windows = parser.feed(data) { onWindows(windows) }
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
    public func startHelper(onWindows: @escaping @Sendable ([BottleWindow]) -> Void,
                            onExit: @escaping @Sendable () -> Void) throws -> BottleHelper {
        if !bottle.config.macFolderAccess { try Isolation.disconnect(prefix: bottle.prefix) }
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
                                onWindows: onWindows, onExit: onExit)
    }
}
