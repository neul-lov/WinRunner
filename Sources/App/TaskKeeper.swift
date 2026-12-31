import AppKit
import Carbon.HIToolbox
import Core
import notify

/// 이 앱과 작업 관리자 지킴이가 주고받는 신호. 답이 없는 쪽을 기다리지 않도록 파이프 대신 맥의 알림을 쓴다.
enum TaskSignal {
    static let open = ModeSignal.name + ".tasks", opened = open + ".ok"
    static let ping = open + ".ping", pong = open + ".pong"
    static let noKey = open + ".nokey"
    /// 시험에서 단축키를 누른 것처럼 한다.
    static let press = open + ".press"

    static var now: UInt64 { clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1_000_000 }

    static func post(_ name: String, state: UInt64 = 0) {
        var token = NOTIFY_TOKEN_INVALID
        notify_register_check(name, &token)
        notify_set_state(token, state)
        notify_post(name)
        notify_cancel(token)
    }

    @MainActor static func listen(_ name: String, _ work: @escaping @MainActor (UInt64) -> Void) -> Int32 {
        var token = NOTIFY_TOKEN_INVALID
        notify_register_dispatch(name, &token, .main) { token in
            var state: UInt64 = 0
            notify_get_state(token, &state)
            MainActor.assumeIsolated { work(state) }
        }
        return token
    }
}

/// 앱 쪽. 지킴이를 띄우고, 지킴이가 단축키를 받아 열어 달라고 하면 연다.
@MainActor
final class TaskKeeperLink {
    static let argument = "--task-keeper"
    /// 지킴이는 1초 안에 답이 없으면 스스로 연다. 그 뒤에 늦게 깨어나 창을 하나 더 열지 않게 한다.
    static let patience: UInt64 = 1000
    private var process: Process?
    private var lifeline: Pipe?
    private var tokens: [Int32] = []
    private var bottle = ""
    private var starts: [Date] = []
    private let open: () -> Void
    /// 지킴이를 쓸 수 없다. 앱이 직접 단축키를 받아야 한다.
    private let failed: () -> Void

    init(open: @escaping () -> Void, noKey: @escaping () -> Void, failed: @escaping () -> Void) {
        self.open = open
        self.failed = failed
        tokens = [
            TaskSignal.listen(TaskSignal.open) { asked in
                guard TaskSignal.now < asked + Self.patience - 200 else { return }
                TaskSignal.post(TaskSignal.opened, state: asked)
                open()
            },
            TaskSignal.listen(TaskSignal.ping) { TaskSignal.post(TaskSignal.pong, state: $0) },
            TaskSignal.listen(TaskSignal.noKey) { _ in noKey() },
        ]
    }

    /// 지킴이는 이 앱과 다른 작은 앱이다. 같은 앱을 두 번 켜면 Dock이나 '열기'가 엉뚱한 쪽을 부를 수 있다.
    func start(bottle: String) {
        if process?.isRunning == true, self.bottle == bottle { return }
        stop()
        self.bottle = bottle
        starts = starts.filter { $0.timeIntervalSinceNow > -60 } + [Date()]
        guard starts.count <= 3 else { return failed() }
        let process = Process(), pipe = Pipe()
        process.executableURL = Bundle.main.bundleURL.appending(path: "Contents/Helpers/TaskManager.app/Contents/MacOS/TaskManager")
        process.arguments = [Self.argument, bottle, Bundle.main.bundlePath]
        process.standardInput = pipe
        process.terminationHandler = { [weak self] ended in
            Task { @MainActor in
                guard let self, self.process === ended else { return }
                self.process = nil
                self.start(bottle: self.bottle)
            }
        }
        guard (try? process.run()) != nil else { return failed() }
        self.process = process
        lifeline = pipe
    }

    private func stop() {
        let old = process
        process = nil
        old?.terminate()
        lifeline = nil
    }
}

/// 지킴이 쪽. 따로 도는 작은 앱이라 WinRunner와 Wine이 모두 멈춰도 단축키를 받는다.
/// WinRunner가 답하면 WinRunner의 작업 관리자가 열리고, 답이 없으면 여기서 같은 창을 직접 연다.
/// 윈도우 모드이고 윈도우 바탕화면이 지금 보일 때만 연다. WinRunner가 끝나면 함께 끝난다.
@MainActor
final class TaskKeeper: NSObject, NSApplicationDelegate {
    static var shared: TaskKeeper?
    private let app = getppid(), bottle: String, bundle: String
    private var key: HotKey?
    private var tokens: [Int32] = []
    private var modeToken = NOTIFY_TOKEN_INVALID
    private var sources: [any DispatchSourceProtocol] = []
    private var asked: UInt64 = 0
    #if DEBUG
    private var asked0: UInt64 = 0
    #endif
    private var mode: WindowsMode?
    private var window: ShellWindow?
    private var watch: Task<Void, Never>?
    private var isLeaving = false

    static func run(_ arguments: [String]) {
        guard arguments.count >= 3 else { return }
        let keeper = TaskKeeper(bottle: arguments[1], bundle: arguments[2])
        shared = keeper
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = keeper
        app.run()
    }

    private init(bottle: String, bundle: String) {
        self.bottle = bottle
        self.bundle = bundle
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        SelfTest.hideIfAsked()
        #endif
        signal(SIGINT, SIG_IGN)
        // 맥이 뒤에서 쉬는 앱으로 보고 늦추지 않게 한다. 정해진 일이 없어 CPU는 쓰지 않는다.
        _ = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "작업 관리자 단축키")
        let exit = DispatchSource.makeProcessSource(identifier: app, eventMask: .exit, queue: .main)
        exit.setEventHandler { MainActor.assumeIsolated { TaskKeeper.shared?.appEnded() } }
        exit.resume()
        let pipe = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: .main)
        pipe.setEventHandler { MainActor.assumeIsolated { TaskKeeper.shared?.appEnded() } }
        pipe.resume()
        sources = [exit, pipe]
        guard getppid() == app, app > 1 else { return appEnded() }
        notify_register_check(ModeSignal.name, &modeToken)
        tokens = [
            TaskSignal.listen(ModeSignal.name) { [weak self] _ in self?.modeChanged() },
            TaskSignal.listen(TaskSignal.opened) { [weak self] asked in if asked == self?.asked { self?.asked = 0 } },
            TaskSignal.listen(TaskSignal.pong) { [weak self] _ in self?.answered = Date() },
        ]
        #if DEBUG
        tokens.append(TaskSignal.listen(TaskSignal.press) { [weak self] _ in self?.press() })
        testIfAsked()
        #endif
        modeChanged()
    }

    /// 앱이 다시 시작되는 중이면 새 앱이 자기 지킴이를 띄운다.
    private func appEnded() { if !isLeaving { exit(0) } }

    private var isModeOn: Bool {
        var state: UInt64 = 0
        notify_get_state(modeToken, &state)
        return state == UInt64(app) << 1 | 1
    }

    private func modeChanged() {
        guard isModeOn else {
            key?.remove()
            key = nil
            window?.close()
            return
        }
        #if DEBUG
        if SelfTest.isInvisible { return }
        #endif
        guard key == nil else { return }
        key = HotKey(kVK_Escape, cmdKey | shiftKey) { [weak self] in self?.press() }
        if key == nil { TaskSignal.post(TaskSignal.noKey) }
    }

    /// WinRunner의 창과, 지금 화면에 보이는 것
    private func screen() -> [(pid: pid_t, layer: Int, frame: CGRect)] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap {
            guard let pid = $0[kCGWindowOwnerPID as String] as? pid_t, let layer = $0[kCGWindowLayer as String] as? Int,
                  let bounds = $0[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return (pid, layer, frame)
        }
    }

    /// 다른 데스크탑의 맥 화면을 보고 있으면 거기에 띄우지 않는다.
    private var isDesktopVisible: Bool { isModeOn && screen().contains { $0.pid == app && $0.layer == NSWindow.Level.modeDesktop.rawValue } }

    private func press() {
        guard isModeOn else { return }
        if let window { return show(window) }
        guard asked == 0 else { return }
        let time = TaskSignal.now
        asked = time
        #if DEBUG
        asked0 = time
        #endif
        TaskSignal.post(TaskSignal.open, state: time)
        Task {
            try? await Task.sleep(for: .milliseconds(TaskKeeperLink.patience))
            guard asked == time else { return }
            asked = 0
            open()
        }
    }

    // MARK: 직접 여는 작업 관리자

    private(set) var answered = Date.distantPast
    /// 직접 연 뒤에 WinRunner가 다시 답하는지
    var isAppAnswering: Bool { answered.timeIntervalSinceNow > -4 }

    private func open() {
        guard isDesktopVisible, let screen = NSScreen.screens.first else { return }
        let workspace = Workspace.standard()
        guard let bottle = try? workspace.bottle(id: bottle), let runner = try? WineRunner(workspace: workspace, bottle: bottle) else { return }
        answered = .distantPast
        let mode = WindowsMode()
        mode.keeper = self
        self.mode = mode
        let window = ShellWindow(kind: .tasks(TaskManagerModel(runner: runner, mode: mode)), area: screen.frame.insetBy(dx: 0, dy: 48), offset: 0, mode: mode)
        window.level = .modeKeeper
        self.window = window
        #if DEBUG
        print("keeper opened", TaskSignal.now - asked0); fflush(stdout)
        #endif
        show(window)
        #if DEBUG
        print("keeper shown", TaskSignal.now - asked0); fflush(stdout)
        #endif
        watch = Task { [weak self] in
            while !Task.isCancelled {
                TaskSignal.post(TaskSignal.ping, state: TaskSignal.now)
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                if self.isDesktopVisible { if !window.isVisible { window.orderFrontRegardless() } } else { window.orderOut(nil) }
            }
        }
    }

    private func show(_ window: ShellWindow) {
        guard isDesktopVisible else { return }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // 게임이 마우스를 붙잡은 채 멈췄을 수 있다.
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    func closed() {
        watch?.cancel()
        watch = nil
        window = nil
        mode = nil
    }

    /// 창이 화면에 있는 프로세스와, 화면을 다 덮은 프로세스(전체 화면 게임)
    func windowOwners() -> (visible: Set<pid_t>, games: Set<pid_t>) {
        let list = screen().filter { $0.pid != app && $0.pid != getpid() && $0.layer >= NSWindow.Level.modeWindow.rawValue }
        let size = CGDisplayBounds(CGMainDisplayID())
        return (Set(list.map(\.pid)), Set(list.filter { $0.frame.contains(size) }.map(\.pid)))
    }

    /// 멈춘 WinRunner를 끝내고 다시 연다. 윈도우 프로그램은 그대로 남아 새 화면에 다시 나온다.
    func restartApp() {
        guard getppid() == app, !isLeaving else { return }
        isLeaving = true
        var options: [String] = []
        #if DEBUG
        options = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("WINRUNNER_") }.flatMap { ["--env", "\($0.key)=\($0.value)"] }
        #endif
        let opener = Process()
        opener.executableURL = URL(filePath: "/bin/sh")
        opener.arguments = ["-c", "pid=$1; shift; while kill -0 \"$pid\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$@\"", "sh", String(app), bundle] + options
        opener.standardInput = FileHandle.nullDevice
        guard (try? opener.run()) != nil else { isLeaving = false; return }
        kill(app, SIGKILL)
        exit(0)
    }

    #if DEBUG
    /// WINRUNNER_SELFTEST 옆의 .keeper 파일에 쓴 줄을 실행한다. 앱이 멈춰 있어도 된다. list | image <파일> | delete | all | app | yes | close | page <이름>
    private func testIfAsked() {
        guard let path = ProcessInfo.processInfo.environment["WINRUNNER_SELFTEST"].map({ $0 + ".keeper" }) else { return }
        Task {
            var done = 0
            while true {
                try? await Task.sleep(for: .milliseconds(100))
                let lines = ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n")
                guard lines.count > done else { continue }
                let words = lines[done].split(separator: " ", maxSplits: 1).map(String.init)
                done += 1
                defer { fflush(stdout) }
                guard let window, case .tasks(let tasks) = window.kind else { print("keeper", words[0], "| window none, mode", isModeOn, "desktop", isDesktopVisible); continue }
                switch words[0] {
                case "list":
                    print("keeper level", window.level.rawValue, "visible", window.isVisible, "app answers", tasks.isAppAnswering, "notice", tasks.notice ?? "-", "chosen", tasks.selection.map { "\($0)" } ?? "-")
                    for g in tasks.groups where g.section != .system { print("  \(g.section.name)|\(g.name)|cpu \(g.cpu.map { String(format: "%.3f", $0) } ?? "-")|\(g.processes.map { "\($0.id.pid):\(tasks.status($0))" })") }
                case "image":
                    guard let view = window.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: image)
                    try? image.representation(using: .png, properties: [:])?.write(to: URL(filePath: words[1]))
                case "page": TaskManagerModel.Page(rawValue: words[1]).map { tasks.page = $0 }
                case "delete": tasks.endSelected()
                case "all": tasks.question = .everything
                case "app": tasks.question = .app
                case "yes": tasks.answer(true)
                case "close": window.close()
                default: break
                }
            }
        }
    }
    #endif
}
