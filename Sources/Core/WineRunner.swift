import Foundation

/// 보틀 하나에서 윈도우 프로그램을 실행하고 종료한다.
public struct WineRunner: Sendable {
    public let workspace: Workspace
    public let bottle: Bottle
    public let engine: Engine

    public init(workspace: Workspace, bottle: Bottle, engine: Engine) {
        self.workspace = workspace
        self.bottle = bottle
        self.engine = engine
    }

    public init(workspace: Workspace, bottle: Bottle) throws {
        self.init(workspace: workspace, bottle: bottle, engine: try workspace.engine(id: bottle.config.engineID))
    }

    /// 프로그램을 시작하고 바로 돌아온다. 끝나면 onExit에 종료 코드와 로그 파일을 넘긴다. 돌려주는 값은 로그 파일이다.
    @discardableResult
    public func start(_ program: String, arguments: [String] = [],
                      onExit: @escaping @Sendable (Int32, URL) -> Void) throws -> URL {
        try prepare()
        let arguments = SteamScreen.isReady(bottle.prefix) ? SteamScreen.arguments(for: program, arguments) : arguments
        let log = try workspace.newLogFile(for: bottle, program: program)
        let header = """
        보틀: \(bottle.name) (\(bottle.id))
        엔진: \(engine.manifest.name) \(engine.manifest.version)
        실행: \(([program] + arguments.map(LogFiles.shown)).joined(separator: " "))
        시작: \(Date().formatted(.iso8601))
        ----

        """
        try Data(header.utf8).write(to: log)
        LogFiles.tidy(workspace.logFiles(for: bottle)) { OpenFiles.paths(processes()) }
        let output = try LogFiles.append(to: log), size = LogFiles.watch(log)

        let process = wineProcess([program] + arguments)
        process.currentDirectoryURL = startFolder(for: program)
        process.standardOutput = output
        process.standardError = output
        process.terminationHandler = { finished in
            let code = finished.terminationStatus
            size.cancel()
            try? output.write(contentsOf: Data("----\n종료: \(Date().formatted(.iso8601)), 코드 \(code)\n".utf8))
            try? output.close()
            onExit(code, log)
        }
        do { try process.run() } catch {
            size.cancel()
            throw error
        }
        return log
    }

    /// 이 보틀에서 도는 모든 프로세스. Wine은 파일과 연결을 wineserver가 함께 들고 있어 그것도 든다.
    private func processes() -> [pid_t] {
        Leftovers.find(engine: engine.directory, bottle: bottle.directory)
            + [Leftovers.server(program: engine.wineserver, bottle: bottle.prefix)].compactMap { $0 }
    }

    /// 이 보틀의 프로그램이 이 포트에서 연결을 기다리는지
    public func isListening(on port: Int) -> Bool { OpenFiles.listeningPorts(processes()).contains(port) }

    /// 프로그램 둘을 함께 켜도 같은 파일을 동시에 바꾸지 않게 한다.
    private static let preparing = NSLock()
    /// 이 앱에서 한 번 켜 본 엔진. 새 엔진이거나 macOS가 바뀐 뒤 처음 켤 때는 Rosetta가 번역하느라 오래 걸린다. preparing으로 잠그고 쓴다.
    nonisolated(unsafe) private static var warmEngines = Set<URL>()

    /// 프로그램을 시작하기 전에 할 일. 꺼져 있던 보틀은 여기서 켜진다.
    func prepare() throws {
        try Self.preparing.withLock {
            try prepareFiles()
            guard !isActive() else { return }
            clearIfDead()
            try startEngine()
        }
    }

    private func startEngine() throws {
        // Wine은 켜질 때마다 맥 이름(예: macbook.local)에서 도메인 'local'을 가져와 'wpad.local'이라는 프록시 서버를 찾는다.
        // 없는 이름에도 주소를 돌려주는 통신사에서는 스팀 업데이트가 그 주소를 기다리다 멈추므로 도메인을 비운다.
        try run(wineProcess(["reg.exe", "add", "HKLM\\System\\CurrentControlSet\\Services\\Tcpip\\Parameters",
                             "/v", "Domain", "/d", "", "/f"]), name: "네트워크 준비", timeout: Self.warmEngines.contains(engine.directory) ? 60 : 180)
        Self.warmEngines.insert(engine.directory)
    }

    private func prepareFiles() throws {
        if !bottle.config.macFolderAccess {
            try Isolation.disconnect(prefix: bottle.prefix)
        }
        SteamScreen.keepFixed(self)
        KoreanFonts.linkFiles(prefix: bottle.prefix)
        KoreanFonts.linkSystemFonts(prefix: bottle.prefix, engine: engine.sharedData)
        try addGraphicsFiles()
        try SharedRuntimes.install(engine: engine.sharedData, prefix: bottle.prefix, isActive: isActive)
    }

    /// Wine은 보틀의 시스템 폴더에 이름이 있는 DLL만 찾는다. DXMT가 더한 winemetal.dll은 보틀을 만들 때 들어가지 않으므로 넣어 준다.
    private func addGraphicsFiles() throws {
        let fm = FileManager.default
        for (source, target) in [("x86_64-windows", "system32"), ("i386-windows", "syswow64")] {
            let from = engine.library.appending(path: source + "/winemetal.dll")
            let folder = bottle.prefix.appending(path: "drive_c/windows/" + target)
            let to = folder.appending(path: "winemetal.dll")
            guard fm.fileExists(atPath: from.path), fm.fileExists(atPath: folder.path),
                  !fm.contentsEqual(atPath: from.path, andPath: to.path) else { continue }
            try Data(contentsOf: from).write(to: to, options: .atomic)
        }
    }

    /// 창의 닫기 버튼과 같다. 저장하지 않은 내용이 있으면 프로그램이 물어본다.
    /// force면 묻지 않고 바로 끝낸다.
    public func requestClose(_ program: String, force: Bool = false) throws {
        let process = wineProcess(["taskkill"] + (force ? ["/f"] : []) + ["/im", program])
        try run(process, name: "종료 요청", timeout: 20)
    }

    /// wineserver가 죽은 뒤 멈춘 채 남은 프로그램을 치운다. 새 엔진을 켜도 이것들은 이어지지 않는다. 치운 것이 있으면 true.
    public func clearDeadEngine() -> Bool { Self.preparing.withLock { clearIfDead() } }

    /// 느리기만 한 엔진을 건드리지 않게, Wine에 물어도 맥에서 찾아도 wineserver가 없을 때만 한다.
    /// 막 켜지는 보틀에도 wineserver가 잠깐 없으므로 오래된 프로그램이 있는지도 본다.
    @discardableResult
    private func clearIfDead() -> Bool {
        let left = Leftovers.find(engine: engine.directory, bottle: bottle.directory)
        guard left.contains(where: { Leftovers.startDate(of: $0).map { Date().timeIntervalSince($0) > 10 } ?? false }),
              Leftovers.server(program: engine.wineserver, bottle: bottle.prefix) == nil, !isActive() else { return false }
        try? forceStop()
        return true
    }

    /// 보틀 안의 모든 프로그램을 바로 끝낸다. 저장하지 않은 내용은 사라진다.
    public func forceStop() throws {
        // 오래 걸려도 아래에서 남은 것을 끝낸다.
        if isActive() { try? run(wineserver("-k"), name: "강제 종료", timeout: 20) }
        // 방금 끝낸 프로그램이 정리할 시간을 준 뒤, 그래도 남은 것만 끝낸다.
        for attempt in 0..<20 {
            let left = Leftovers.find(engine: engine.directory, bottle: bottle.directory)
            if left.isEmpty { return }
            if attempt >= 10 { left.forEach { kill($0, SIGKILL) } }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw RunnerError.commandFailed("강제 종료", -1)
    }

    /// wineserver가 꺼지면 메인 큐에서 알린다. 모든 윈도우 프로그램은 그 뒤로 아무 일도 하지 못하고 멈춰 있는다.
    public func watchServer(onExit: @escaping @Sendable () -> Void) -> (any DispatchSourceProcess)? {
        guard let server = Leftovers.server(program: engine.wineserver, bottle: bottle.prefix) else { return nil }
        let source = DispatchSource.makeProcessSource(identifier: server, eventMask: .exit, queue: .main)
        source.setEventHandler(handler: onExit)
        source.resume()
        return source
    }

    /// 보틀에서 무엇이든 실행 중인지
    public func isActive() -> Bool {
        let process = wineserver("-k0")
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// 엔진을 새로 만들기 전에 켠 프로그램이 남아 있는지. 다시 켜야 새 엔진을 쓴다.
    public var isEngineOutdated: Bool {
        let files = ["winemac.so", "ntdll.so"].map { engine.library.appending(path: "x86_64-unix/" + $0) } + [engine.wineserver]
        guard let built = files.compactMap({ try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date }).max()
        else { return false }
        return Leftovers.find(engine: engine.directory, bottle: bottle.directory)
            .contains { Leftovers.isUserProgram($0) && Leftovers.startDate(of: $0).map { $0 < built } ?? false }
    }

    func initializePrefix() throws {
        let log = try workspace.newLogFile(for: bottle, program: "wineboot")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try FileHandle(forWritingTo: log)
        defer { try? output.close() }
        let process = wineProcess(["wineboot", "--init"])
        process.standardOutput = output
        process.standardError = output
        do {
            try run(process, name: "보틀 만들기", timeout: 180)
            try importRegistry(KoreanFonts.registryFile, name: "한글 글꼴 연결")
            try applyWindowsLook()
            // 레지스트리가 디스크에 다 써질 때까지 기다린다.
            try run(wineserver("-w"), name: "보틀 마무리", timeout: 60)
        } catch {
            try? forceStop()
            throw error
        }
        if !bottle.config.macFolderAccess {
            try Isolation.disconnect(prefix: bottle.prefix)
        }
    }

    func importRegistry(_ content: String, name: String) throws {
        let file = "winrunner-\(UUID().uuidString.prefix(8)).reg"
        let url = bottle.prefix.appending(path: "drive_c/" + file)
        // UTF-16이 아니면 regedit이 hex(7) 값을 다른 글자 방식으로 읽는다.
        try (Data([0xFF, 0xFE]) + (content.data(using: .utf16LittleEndian) ?? Data())).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try run(wineProcess(["regedit", "/S", "C:\\" + file]), name: name, timeout: 60)
    }

    // MARK: 프로세스 만들기

    /// 윈도우처럼 프로그램은 자기 폴더에서, 나머지는 사용자 폴더에서 시작한다. 게임은 이 폴더에서 자기 파일을 찾는다.
    func startFolder(for program: String) -> URL {
        let files = BottleFiles(bottle: bottle)
        if let slash = program.lastIndex(of: "\\"), let folder = files.folder(at: String(program[...slash])) { return folder }
        let user = files.userFolder("Desktop").deletingLastPathComponent()
        return files.contains(user) && FileManager.default.fileExists(atPath: user.path) ? user : bottle.prefix
    }

    func environment(base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        // 앱을 실행한 쪽의 WINE*, DYLD_* 값이나 비밀 값이 윈도우 프로그램에 넘어가지 않게 필요한 것만 고른다.
        var env = base.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL"].contains($0.key) }
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        if env["LANG"] == nil { env["LANG"] = "ko_KR.UTF-8" }
        for (name, value) in engine.manifest.environment ?? [:] where name.hasPrefix("WINE") || name.hasPrefix("DXMT_") {
            env[name] = value
        }
        if engine.upscales { env["DXMT_CONFIG_FILE"] = GameGraphics.windowsPath }
        env["WINEPREFIX"] = bottle.prefix.path
        env["WINEDEBUG"] = "fixme-all"
        // 그래픽 변환 도구는 오류만 남긴다. 기본값은 실행할 때마다 기능 목록을 150줄 넘게 쓴다.
        env["MVK_CONFIG_LOG_LEVEL"] = "1"
        // 영상 부품(GStreamer) 목록을 보틀에 적어 둔다. 원래 자리(~/.cache)는 막혀 있어, 스팀을 켤 때마다 부품 250개를 다시 열어 보며 2초를 썼다.
        env["GST_REGISTRY_1_0"] = bottle.prefix.appending(path: "winrunner-media-\(engine.id).bin").path
        // 맥의 Command+Tab과 Dock에 윈도우 프로그램이 나오지 않게 한다. engine/winemac-mac-apps.patch가 읽는다.
        env["WINRUNNER_HIDE_FROM_MAC"] = "1"
        // 윈도우 모드가 켜져 있을 때만 창을 보이게 한다. 꺼져 있으면 새로 뜨는 창과 오류 창도 숨는다.
        env["WINRUNNER_MODE"] = ModeSignal.name
        // 맥에 바로가기와 파일 연결을 만들지 않게 한다. 오류가 난 프로그램은 디버거 창을 띄우지 않고 바로 끝나게 한다.
        env["WINEDLLOVERRIDES"] = "winemenubuilder.exe=d;winedbg.exe=d"
        return env
    }

    func wineProcess(_ arguments: [String]) -> Process {
        let process = Process()
        if bottle.config.macFolderAccess {
            process.executableURL = engine.wine
            process.arguments = arguments
        } else {
            process.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
            process.arguments = ["-p", Isolation.sandboxProfile(prefix: bottle.prefix, engine: engine.directory),
                                 engine.wine.path] + arguments
        }
        return configured(process)
    }

    private func wineserver(_ argument: String) -> Process {
        let process = Process()
        process.executableURL = engine.wineserver
        process.arguments = [argument]
        return configured(process)
    }

    private func configured(_ process: Process) -> Process {
        writeGameGraphics()
        process.environment = environment()
        process.currentDirectoryURL = bottle.prefix
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }

    private func run(_ process: Process, name: String, timeout: TimeInterval) throws {
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        if done.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            throw RunnerError.commandFailed(name + " 시간 초과", -1)
        }
        guard process.terminationStatus == 0 else {
            throw RunnerError.commandFailed(name, process.terminationStatus)
        }
    }
}
