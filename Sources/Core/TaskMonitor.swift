import Darwin
import Foundation
import IOKit

/// 작업 관리자에 나오는, 이 보틀에서 도는 프로세스 하나. 값은 모두 맥이 알려 준 것이라 Wine이 멈춰 있어도 읽을 수 있다.
public struct WindowsProcess: Equatable, Sendable, Identifiable {
    /// 프로세스 번호는 다시 쓰이므로 시작한 때(1970년부터 마이크로초)까지 같아야 같은 프로세스다.
    public struct ID: Hashable, Sendable {
        public let pid: pid_t
        let start: UInt64
        init(pid: pid_t, start: UInt64) { self.pid = pid; self.start = start }
    }
    public let id: ID
    /// 윈도우 경로
    public internal(set) var path: String
    public var name: String { path.split(separator: "\\").last.map(String.init) ?? path }
    /// 실행 파일에 적힌 이름. 없으면 파일 이름
    public let title: String
    public let is32Bit: Bool?
    public let user: String
    public let threads: Int
    public let memory: UInt64
    /// 맥이 멈춰 세운 프로세스
    public let isSuspended: Bool
    /// 맥 전체에 대한 비율(0...1). 두 번은 재야 알 수 있어 처음에는 nil이다.
    public var cpu: Double?
    public var gpu: Double?
    /// 1초에 읽고 쓴 바이트
    public var disk: Double?

    /// Wine이 뒤에서 켜 두는 것. 끄면 윈도우 전체가 흔들린다.
    public var isSystem: Bool { Leftovers.background.contains(name.lowercased()) && !isSteam || isServer }
    public var isServer: Bool { name == "wineserver" }
    var isSteam: Bool { WineRunner.isSteam(path) || name.lowercased() == "steamservice.exe" }
}

/// 맥 전체의 사용량
public struct MachineLoad: Equatable, Sendable {
    public var cpu: Double?
    public var gpu: Double?
    public var gpuMemory: UInt64 = 0
    public var memoryUsed: UInt64 = 0, memoryTotal: UInt64 = 0, memoryCompressed: UInt64 = 0, memoryCached: UInt64 = 0, swapUsed: UInt64 = 0
    /// 1초에 오간 바이트
    public var diskRead: Double?, diskWrite: Double?
    public var received: Double?, sent: Double?
    public init() {}
    public var memory: Double { memoryTotal == 0 ? 0 : Double(memoryUsed) / Double(memoryTotal) }
}

public struct TaskSnapshot: Equatable, Sendable {
    public var processes: [WindowsProcess] = []
    public var machine = MachineLoad()
    public init() {}
}

/// 작업 관리자가 보여 줄 것을 읽고, 고른 프로세스를 끝낸다. Wine에는 아무것도 묻지 않는다.
public actor TaskMonitor {
    private let runner: WineRunner
    private struct Fixed { let path, title: String; let is32Bit: Bool? }
    /// 이름을 이만큼 못 읽으면 더 알아보지 않는다(마이크로초).
    private static let patience: UInt64 = 10_000_000
    private struct Counters { var cpu: UInt64, disk: UInt64, gpu: UInt64 }
    private var known: [WindowsProcess.ID: Fixed] = [:]
    private var last: [WindowsProcess.ID: Counters] = [:]
    private var lastMachine: (cpuBusy: UInt64, cpuAll: UInt64, read: UInt64, write: UInt64, received: UInt64, sent: UInt64)?
    private var lastTime: UInt64 = 0
    private lazy var games = runner.steamGames()
    private var users: [uid_t: String] = [:]

    private static let timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom)
    }()
    private static let cores = Double(ProcessInfo.processInfo.activeProcessorCount)

    public init(runner: WineRunner) { self.runner = runner }

    public func sample() -> TaskSnapshot {
        let time = clock_gettime_nsec_np(CLOCK_UPTIME_RAW), elapsed = lastTime == 0 ? 0 : Double(time - lastTime)
        lastTime = time
        let gpu = Graphics.read()
        var snapshot = TaskSnapshot(), counters: [WindowsProcess.ID: Counters] = [:], fixed: [WindowsProcess.ID: Fixed] = [:]
        for pid in pids() {
            guard let info = Self.info(of: pid) else { continue }
            let id = info.id
            guard let what = known[id] ?? describe(pid) else { continue }
            // 막 생긴 프로세스는 아직 윈도우 프로그램으로 바뀌기 전이라 이름이 wine이다. 제대로 읽힐 때까지 다시 읽는다.
            if Leftovers.isFull(what.path) || what.path == "wineserver" || UInt64(Date().timeIntervalSince1970 * 1e6) > id.start + Self.patience { fixed[id] = what }
            var usage = rusage_info_v4(), task = proc_taskinfo()
            let hasUsage = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            } == 0
            guard hasUsage else { continue }
            proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, Int32(MemoryLayout.size(ofValue: task)))
            let now = Counters(cpu: usage.ri_user_time + usage.ri_system_time, disk: usage.ri_diskio_bytesread + usage.ri_diskio_byteswritten, gpu: gpu.processes[pid] ?? 0)
            counters[id] = now
            var process = WindowsProcess(id: id, path: what.path, title: what.title, is32Bit: what.is32Bit, user: user(info.uid), threads: Int(task.pti_threadnum),
                                         memory: usage.ri_phys_footprint, isSuspended: info.isStopped)
            if let before = last[id], elapsed > 0 {
                func grown(_ a: UInt64, _ b: UInt64) -> Double { b > a ? Double(b - a) : 0 }
                process.cpu = min(1, grown(before.cpu, now.cpu) * Self.timebase / elapsed / Self.cores)
                process.gpu = min(1, grown(before.gpu, now.gpu) / elapsed)
                process.disk = grown(before.disk, now.disk) / elapsed * 1e9
            }
            snapshot.processes.append(process)
        }
        (known, last) = (fixed, counters)
        snapshot.machine = machine(elapsed: elapsed, gpu: gpu)
        return snapshot
    }

    /// 바로 끝낸다. 맥이 직접 끝내므로 프로그램이나 Wine이 멈춰 있어도 된다. 저장하지 않은 내용은 사라진다.
    /// 끝내기 직전에 이 보틀의 그 프로세스가 맞는지 다시 확인한다. 끝나지 않고 남은 것을 돌려준다.
    public func end(_ targets: [WindowsProcess.ID]) async -> [WindowsProcess.ID] {
        let mine = Set(pids())
        func isAlive(_ id: WindowsProcess.ID) -> Bool { Self.info(of: id.pid)?.id == id }
        let real = targets.filter { mine.contains($0.pid) && isAlive($0) }
        real.forEach { kill($0.pid, SIGKILL) }
        for _ in 0..<30 {
            if !real.contains(where: isAlive) { return [] }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return real.filter(isAlive)
    }

    /// 사람이 쓰는 게임 이름. 스팀 게임이 아니면 nil
    public func gameNames(_ paths: Set<String>) -> [String: String] {
        var names: [String: String] = [:]
        for path in paths {
            guard let folder = SteamLibrary.place(of: path)?.game else { continue }
            if !games.contains(where: { $0.folder.caseInsensitiveCompare(folder) == .orderedSame }) { games = runner.steamGames() }
            names[path] = games.first { $0.folder.caseInsensitiveCompare(folder) == .orderedSame }?.name ?? folder
        }
        return names
    }

    private func pids() -> [pid_t] {
        Leftovers.find(engine: runner.engine.directory, bottle: runner.bottle.directory)
            + [Leftovers.server(program: runner.engine.wineserver, bottle: runner.bottle.prefix)].compactMap { $0 }
    }

    /// 끝났지만 아직 치워지지 않은 프로세스는 없는 것으로 본다.
    private static func info(of pid: pid_t) -> (id: WindowsProcess.ID, uid: uid_t, isStopped: Bool)? {
        var info = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout.size(ofValue: info))) > 0, info.pbi_status != UInt32(SZOMB) else { return nil }
        return (.init(pid: pid, start: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec), info.pbi_uid, info.pbi_status == UInt32(SSTOP))
    }

    private func user(_ id: uid_t) -> String {
        if let name = users[id] { return name }
        let name = getpwuid(id).map { String(cString: $0.pointee.pw_name) } ?? "\(id)"
        users[id] = name
        return name
    }

    private static let systemTitles = [
        "services.exe": "서비스 및 컨트롤러 앱", "explorer.exe": "Windows 탐색기", "svchost.exe": "서비스 호스트", "rpcss.exe": "원격 프로시저 호출",
        "plugplay.exe": "플러그 앤 플레이", "winedevice.exe": "장치 드라이버 호스트", "lsass.exe": "로컬 보안 기관", "conhost.exe": "콘솔 창 호스트",
        "start.exe": "시작 도우미", "winrunner-helper.exe": "WinRunner 창 도우미", "wineserver": "윈도우 엔진(Wine 서버)",
    ]

    private func describe(_ pid: pid_t) -> Fixed? {
        let files = BottleFiles(bottle: runner.bottle)
        guard let path = Leftovers.windowsPath(of: pid, files: files) else { return nil }
        let name = path.split(separator: "\\").last.map { $0.lowercased() } ?? ""
        let details = files.file(at: path).flatMap(ProgramDetails.init)
        let builtIn = BottleProgram.builtIn.first { $0.command.lowercased().split(separator: "\\").last.map(String.init) == name }?.name
        return Fixed(path: path, title: Self.systemTitles[name] ?? builtIn ?? details?.title ?? path.split(separator: "\\").last.map(String.init) ?? path, is32Bit: details?.is32Bit)
    }

    // MARK: 맥 전체

    private func machine(elapsed: Double, gpu: Graphics) -> MachineLoad {
        var load = MachineLoad()
        load.gpu = gpu.load
        load.gpuMemory = gpu.memory
        load.memoryTotal = ProcessInfo.processInfo.physicalMemory
        var memory = vm_statistics64(), count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let gotMemory = withUnsafeMutablePointer(to: &memory) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        } == KERN_SUCCESS
        if gotMemory {
            // 맥의 활성 상태 보기와 같은 셈: 앱 메모리 + 고정 + 압축
            let page = UInt64(getpagesize()), app = UInt64(memory.internal_page_count) - min(UInt64(memory.internal_page_count), UInt64(memory.purgeable_count))
            load.memoryCompressed = UInt64(memory.compressor_page_count) * page
            load.memoryUsed = min(load.memoryTotal, (app + UInt64(memory.wire_count)) * page + load.memoryCompressed)
            load.memoryCached = (UInt64(memory.external_page_count) + UInt64(memory.purgeable_count)) * page
        }
        var swap = xsw_usage(), swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 { load.swapUsed = swap.xsu_used }

        var ticks = host_cpu_load_info(), tickCount = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        withUnsafeMutablePointer(to: &ticks) {
            _ = $0.withMemoryRebound(to: integer_t.self, capacity: Int(tickCount)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &tickCount) }
        }
        let t = ticks.cpu_ticks, idle = UInt64(t.2), busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3)
        let disk = Self.diskBytes(), network = Self.networkBytes()
        if let before = lastMachine, elapsed > 0 {
            func rate(_ a: UInt64, _ b: UInt64) -> Double { b > a ? Double(b - a) / elapsed * 1e9 : 0 }
            let all = busy + idle
            if all > before.cpuAll, busy >= before.cpuBusy { load.cpu = Double(busy - before.cpuBusy) / Double(all - before.cpuAll) }
            load.diskRead = rate(before.read, disk.read)
            load.diskWrite = rate(before.write, disk.write)
            load.received = rate(before.received, network.received)
            load.sent = rate(before.sent, network.sent)
        }
        lastMachine = (busy, busy + idle, disk.read, disk.write, network.received, network.sent)
        return load
    }

    private static func diskBytes() -> (read: UInt64, write: UInt64) {
        var total: (read: UInt64, write: UInt64) = (0, 0)
        eachService("IOBlockStorageDriver") { service in
            guard let numbers = property(service, "Statistics") as? [String: Any] else { return }
            total.read += (numbers["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            total.write += (numbers["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return total
    }

    /// Wi-Fi와 유선(en으로 시작하는 장치)의 합. VPN처럼 그 위를 다시 지나는 것은 두 번 세지 않게 뺀다.
    private static func networkBytes() -> (received: UInt64, sent: UInt64) {
        var mib = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return (0, 0) }
        var bytes = [UInt8](repeating: 0, count: size), total: (received: UInt64, sent: UInt64) = (0, 0)
        guard sysctl(&mib, 6, &bytes, &size, nil, 0) == 0 else { return (0, 0) }
        bytes.withUnsafeBytes { raw in
            var at = 0
            while at + MemoryLayout<if_msghdr>.size <= size {
                let head = raw.loadUnaligned(fromByteOffset: at, as: if_msghdr.self)
                guard head.ifm_msglen > 0 else { break }
                if Int32(head.ifm_type) == RTM_IFINFO2, at + MemoryLayout<if_msghdr2>.size <= size {
                    let info = raw.loadUnaligned(fromByteOffset: at, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(info.ifm_index), &name) != nil, name[0] == 101, name[1] == 110 { // en
                        total.received += info.ifm_data.ifi_ibytes
                        total.sent += info.ifm_data.ifi_obytes
                    }
                }
                at += Int(head.ifm_msglen)
            }
        }
        return total
    }

    fileprivate static func eachService(_ name: String, _ work: (io_registry_entry_t) -> Void) {
        var list: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &list) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(list) }
        while case let service = IOIteratorNext(list), service != 0 {
            work(service)
            IOObjectRelease(service)
        }
    }

    fileprivate static func property(_ entry: io_registry_entry_t, _ name: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    /// 그래픽 드라이버가 프로세스마다 적어 두는, GPU가 일한 시간(나노초)
    struct Graphics {
        var processes: [pid_t: UInt64] = [:]
        var load: Double?
        var memory: UInt64 = 0

        static func read() -> Graphics {
            var result = Graphics()
            eachService("IOAccelerator") { service in
                if let numbers = property(service, "PerformanceStatistics") as? [String: Any] {
                    if let percent = (numbers["Device Utilization %"] as? NSNumber)?.doubleValue { result.load = min(1, percent / 100) }
                    result.memory = (numbers["In use system memory"] as? NSNumber)?.uint64Value ?? 0
                }
                var clients: io_iterator_t = 0
                guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &clients) == KERN_SUCCESS else { return }
                defer { IOObjectRelease(clients) }
                while case let client = IOIteratorNext(clients), client != 0 {
                    defer { IOObjectRelease(client) }
                    // "pid 123, 이름" 모양이다.
                    guard let creator = property(client, "IOUserClientCreator") as? String, creator.hasPrefix("pid "),
                          let pid = pid_t(creator.dropFirst(4).prefix { $0.isNumber }), let usage = property(client, "AppUsage") as? [[String: Any]] else { continue }
                    result.processes[pid, default: 0] += usage.reduce(0) { $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0) }
                }
            }
            return result
        }
    }
}

/// 실행 파일에서 읽는 이름과 비트 수. 형식: Microsoft가 공개한 PE 문서
struct ProgramDetails: Equatable {
    var title: String?
    var is32Bit: Bool

    init?(file: URL) {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return nil }
        self.init(data)
    }

    init?(_ data: Data) {
        func number(_ at: Int, _ size: Int) -> Int? {
            guard at >= 0, at + size <= data.count else { return nil }
            return (0..<size).reduce(0) { $0 | Int(data[data.startIndex + at + $1]) << (8 * $1) }
        }
        guard number(0, 2) == 0x5A4D, let head = number(0x3C, 4), number(head, 4) == 0x4550, let machine = number(head + 4, 2),
              let sections = number(head + 6, 2), let optional = number(head + 20, 2) else { return nil }
        is32Bit = machine == 0x14C
        for i in 0..<min(sections, 96) {
            let at = head + 24 + optional + i * 40
            guard number(at, 4) == 0x7273_722E, number(at + 4, 4) == 0x63, // .rsrc
                  let size = number(at + 16, 4), let start = number(at + 20, 4), start < data.count else { continue }
            let area = data[(data.startIndex + start)..<(data.startIndex + min(data.count, start + size))]
            func wide(_ text: String) -> Data { text.data(using: .utf16LittleEndian)! }
            for key in ["FileDescription", "ProductName"] where title == nil {
                guard let found = area.range(of: wide(key + "\0")) else { continue }
                var units: [UInt16] = [], at = found.upperBound - data.startIndex
                while let unit = number(at, 2), unit == 0, at < found.upperBound - data.startIndex + 4 { at += 2 } // 4바이트에 맞추는 빈자리
                while units.count < 200, let unit = number(at, 2), unit != 0 { units.append(UInt16(unit)); at += 2 }
                let text = String(decoding: units, as: UTF16.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { title = text }
            }
        }
    }
}

/// 작업 관리자의 한 줄. 한 앱의 프로세스를 하나로 묶는다.
public struct TaskGroup: Equatable, Sendable, Identifiable {
    public enum Section: Int, CaseIterable, Sendable {
        case apps, background, system
        public var name: String {
            switch self { case .apps: "앱"; case .background: "백그라운드 프로세스"; case .system: "Windows 프로세스" }
        }
    }
    public let id: String
    public let name: String
    public let section: Section
    /// 스팀을 끝낼 때는 화면 프로그램을 다시 켜는 steam.exe가 먼저 오게 한다.
    public let processes: [WindowsProcess]
    public let windows: [BottleWindow]
    /// 창이 5초 넘게 답이 없는 프로세스. 같은 프로그램이 여럿이라 어느 것인지 모르면 비어 있어도 isHung은 참이다.
    public let hung: Set<WindowsProcess.ID>
    public let isHung: Bool

    public var cpu: Double? { Self.sum(processes.map(\.cpu)) }
    public var gpu: Double? { Self.sum(processes.map(\.gpu)) }
    public var disk: Double? { Self.sum(processes.map(\.disk)) }
    public var memory: UInt64 { processes.reduce(0) { $0 + $1.memory } }

    private static func sum(_ values: [Double?]) -> Double? {
        let known = values.compactMap { $0 }
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    /// 전체 경로를 알아내지 못한 프로세스를 파일 이름이 같은 창의 경로로 바꾼다. 같은 이름의 창이 여러 경로에 있으면 어느 것인지 모르므로 그대로 둔다.
    public static func settle(_ processes: [WindowsProcess], windows: [BottleWindow]) -> [WindowsProcess] {
        guard processes.contains(where: { !Leftovers.isFull($0.path) && !$0.isServer }) else { return processes }
        let known = Dictionary(windows.map { (WineRunner.fileName($0.executable), Set([$0.executable.lowercased()])) }, uniquingKeysWith: { $0.union($1) })
        return processes.map { process in
            guard !Leftovers.isFull(process.path), !process.isServer, let paths = known[WineRunner.fileName(process.path)], paths.count == 1,
                  let window = windows.first(where: { $0.executable.lowercased() == paths.first }) else { return process }
            var process = process
            process.path = window.executable
            return process
        }
    }

    /// visible: 창 목록을 모를 때(도우미가 없을 때) 화면에 창이 있는 프로세스 번호
    /// owners: 창을 띄운 프로세스 번호(아는 것만), games: 실행 파일 경로와 스팀 게임 이름
    public static func make(_ processes: [WindowsProcess], windows: [BottleWindow], hung: Set<BottleWindow.ID>,
                            owners: [BottleWindow.ID: pid_t], games: [String: String], visible: Set<pid_t> = []) -> [TaskGroup] {
        func key(_ path: String) -> String {
            if WineRunner.isSteam(path) || WineRunner.fileName(path) == "steamservice.exe" { return "steam" }
            // 오류 보고나 치트 방지처럼 게임에 딸린 프로그램도 게임과 한 줄로 묶는다.
            if let common = path.range(of: "\\steamapps\\common\\", options: .caseInsensitive), let game = path[common.upperBound...].split(separator: "\\").first {
                return "game\\" + game.lowercased()
            }
            return path.lowercased()
        }
        let byKey = Dictionary(grouping: processes) { key($0.path) }
        return byKey.map { id, members in
            let members = members.sorted { ($0.name.lowercased() == "steam.exe" ? 0 : 1, $0.id.pid) < ($1.name.lowercased() == "steam.exe" ? 0 : 1, $1.id.pid) }
            let mine = windows.filter { key($0.executable) == id }
            var stuck = Set<WindowsProcess.ID>()
            for window in mine where hung.contains(window.id) {
                let candidates = members.filter { $0.path.caseInsensitiveCompare(window.executable) == .orderedSame }
                if let one = candidates.first(where: { $0.id.pid == owners[window.id] }) ?? (candidates.count == 1 ? candidates[0] : nil) { stuck.insert(one.id) }
            }
            // 여러 개면 창이 있는 프로그램의 이름을 쓴다.
            let main = members.first { p in mine.contains { $0.executable.caseInsensitiveCompare(p.path) == .orderedSame } } ?? members[0]
            let name = id == "steam" ? "Steam" : members.lazy.compactMap { games[$0.path] }.first ?? main.title
            // 바탕화면처럼 Wine이 뒤에서 켜 두는 것은 창이 있어도 앱이 아니다. 명령 프롬프트의 창만 conhost.exe가 띄운다.
            let isSystem = members.allSatisfy(\.isSystem) && (mine.isEmpty || main.name.lowercased() != "conhost.exe")
            return TaskGroup(id: id, name: name, section: isSystem ? .system : mine.isEmpty && !members.contains { visible.contains($0.id.pid) } ? .background : .apps, processes: members, windows: mine,
                             hung: stuck, isHung: mine.contains { hung.contains($0.id) })
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
