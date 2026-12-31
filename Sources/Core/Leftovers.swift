import Darwin
import Foundation

/// 오류로 멈춘 윈도우 프로그램은 `wineserver -k`에도 끝나지 않고 닫히지 않는 창을 남긴다. 그런 프로세스를 찾는다.
enum Leftovers {
    /// 이 엔진으로 실행 중이고, 지금 폴더가 이 보틀 안인 프로세스
    static func find(engine: URL, bottle: URL) -> [pid_t] {
        let engine = engine.resolvingSymlinksInPath().path + "/", bottle = bottle.resolvingSymlinksInPath().path + "/"
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(Int(max(0, count))).filter { path(of: $0, startsWith: engine) && folder(of: $0).hasPrefix(bottle) }
    }

    private static func path(of pid: pid_t, startsWith engine: String) -> Bool {
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        return pid > 0 && proc_pidpath(pid, &path, UInt32(path.count)) > 0 && text(path).hasPrefix(engine)
    }

    /// 프로세스의 지금 폴더. 끝에 /를 붙인다.
    private static func folder(of pid: pid_t) -> String {
        var info = proc_vnodepathinfo()
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, Int32(MemoryLayout.size(ofValue: info))) > 0 else { return "" }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { text(Array($0.bindMemory(to: CChar.self))) } + "/"
    }

    /// 이 보틀의 wineserver. 지금 폴더가 보틀 안이 아니라, 보틀의 장치와 파일 번호로 이름을 지은 임시 폴더다.
    static func server(program: URL, bottle prefix: URL) -> pid_t? {
        var info = stat()
        guard stat(prefix.path, &info) == 0 else { return nil }
        let name = "/server-\(String(UInt32(bitPattern: info.st_dev), radix: 16))-\(String(info.st_ino, radix: 16))/"
        let program = program.resolvingSymlinksInPath().path
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(Int(max(0, count))).first { path(of: $0, startsWith: program) && folder(of: $0).hasSuffix(name) }
    }

    static func startDate(of pid: pid_t) -> Date? {
        var info = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout.size(ofValue: info))) > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(info.pbi_start_tvsec))
    }

    /// Wine이 뒤에서 켜 두는 프로그램. 켜진 채 남아 있어도 화면에 창을 만들지 않는다.
    static let background: Set<String> = [
        "services.exe", "winedevice.exe", "svchost.exe", "plugplay.exe", "rpcss.exe", "explorer.exe", "conhost.exe",
        "lsass.exe", "start.exe", "winrunner-helper.exe", "steamservice.exe",
    ]

    /// 사람이 켠 윈도우 프로그램인지. wineserver처럼 이름이 .exe로 끝나지 않는 것도 뺀다.
    static func isUserProgram(_ pid: pid_t) -> Bool { program(of: pid).map { isUserProgram(command: $0) } ?? false }

    /// 이 프로세스가 돌리는 윈도우 프로그램의 경로
    static func program(of pid: pid_t) -> String? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return nil }
        // 인자 수(4바이트), 실행 파일 경로, 0 몇 개, 첫 인자 순서로 들어 있다. Wine은 첫 인자를 윈도우 명령으로 바꾼다.
        return String(decoding: bytes[4..<size].drop { $0 != 0 }.drop { $0 == 0 }.prefix { $0 != 0 }, as: UTF8.self)
    }

    /// 이 프로세스가 돌리는 실행 파일의 전체 윈도우 경로. 런처가 `Game.exe`처럼 경로 없이 켰으면 명령에는 이름뿐이라, 메모리에 올라온 실행 파일에서 찾는다.
    /// 그래도 모르면 명령에 적힌 이름, 맥의 프로그램(wineserver)이면 파일 이름만 나온다.
    static func windowsPath(of pid: pid_t, files: BottleFiles) -> String? {
        guard let command = program(of: pid) else { return nil }
        let path = path(in: command)
        guard !isFull(path), !command.hasPrefix("/") else { return path }
        let root = files.drive.resolvingSymlinksInPath().path + "/"
        let loaded = loadedPrograms(of: pid).filter { $0.hasPrefix(root) }.map { "C:\\" + $0.dropFirst(root.count).replacingOccurrences(of: "/", with: "\\") }
        var name = WineRunner.fileName(path)
        if !name.hasSuffix(".exe"), let first = name.split(separator: " ").first { name = first + ".exe" }
        // 줄인 이름(PROGRA~1)으로 켰으면 파일 이름도 다를 수 있다. 실행 파일이 하나뿐이면 그것이다.
        return loaded.first { WineRunner.fileName($0) == name } ?? (Set(loaded).count == 1 ? loaded[0] : path)
    }

    /// 드라이브부터 적힌 경로인지. 줄인 이름이 섞였으면 창이 아는 경로와 짝이 맞지 않으므로 아니다.
    static func isFull(_ path: String) -> Bool { path.wholeMatch(of: /[A-Za-z]:\\[^~]*/) != nil && !path.contains("\\..") && !path.contains("\\.\\") }

    /// Wine이 적어 둔 명령에서 실행 파일의 윈도우 경로만 고른다. 맥의 프로그램(wineserver)이면 파일 이름만 남긴다.
    static func path(in command: String) -> String {
        guard let end = command.range(of: ".exe", options: .caseInsensitive)?.upperBound else { return command.split(separator: "/").last.map(String.init) ?? command }
        return command[..<end].replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "/", with: "\\")
    }

    /// 프로세스의 메모리에 올라온 .exe 파일들(맥 경로), 주소 순서
    private static func loadedPrograms(of pid: pid_t) -> [String] {
        var found: [String] = [], at: UInt64 = 0, region = proc_regionwithpathinfo()
        while proc_pidinfo(pid, PROC_PIDREGIONPATHINFO, at, &region, Int32(MemoryLayout.size(ofValue: region))) > 0 {
            let next = region.prp_prinfo.pri_address + region.prp_prinfo.pri_size
            guard next > at else { break }
            at = next
            guard region.prp_vip.vip_path.0 != 0 else { continue }
            let path = withUnsafeBytes(of: region.prp_vip.vip_path) { text(Array($0.bindMemory(to: CChar.self))) }
            if path.lowercased().hasSuffix(".exe"), found.last != path { found.append(path) }
        }
        return found
    }

    static func isUserProgram(command: String) -> Bool {
        guard let end = command.range(of: ".exe", options: .caseInsensitive)?.upperBound else { return false }
        return !background.contains(command[..<end].split(whereSeparator: { "\\/\"".contains($0) }).last.map { $0.lowercased() } ?? "")
    }

    private static func text(_ chars: [CChar]) -> String {
        String(decoding: chars.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}
