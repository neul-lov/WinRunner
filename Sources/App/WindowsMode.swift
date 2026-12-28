import AppKit
import Core
import SwiftUI

/// 맥 화면을 윈도우처럼 바꾸는 모드.
///
/// 맥용 Wine은 모든 창을 한 바탕화면 창에 넣지 못한다. macOS 전체 화면 공간을 쓰면 Wine 창이 다른 공간에
/// 떠서 보이지 않는다. 그래서 화면을 채우는 테두리 없는 창을 바탕화면으로 깔고 Wine 창을 그 위에 둔다.
/// Dock과 메뉴 막대는 설정을 바꿔 숨기지 않고 더 높은 창으로 덮는다. 앱이 갑자기 꺼져도 되돌릴 것이 없다.
@MainActor @Observable
final class WindowsMode {
    static let taskbarHeight: CGFloat = 48

    private(set) var isOn = false
    private(set) var isLocked = false
    private(set) var isStartOpen = false
    private(set) var windows: [BottleWindow] = []
    private(set) var catalog = ProgramCatalog()
    private(set) var now = Date()
    private(set) var toast: String?

    @ObservationIgnored private var runner: WineRunner?
    @ObservationIgnored private var helper: BottleHelper?
    @ObservationIgnored private var helperFailures = 0
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var unlockedBottle: Bottle.ID?
    @ObservationIgnored private var hiddenMainWindows: [NSWindow] = []
    @ObservationIgnored private var previousApp: NSRunningApplication?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private(set) var desktop: ModePanel?
    @ObservationIgnored private(set) var taskbar: ModePanel?
    @ObservationIgnored private(set) var start: ModePanel?
    @ObservationIgnored private(set) var lock: ModePanel?
    @ObservationIgnored private var covers: [ModePanel] = []

    // MARK: 켜고 끄기

    func enter(_ runner: WineRunner) {
        guard !isOn, let screen = NSScreen.screens.first else { return }
        isOn = true
        session += 1
        self.runner = runner
        windows = []
        helperFailures = 0
        now = Date()
        catalog = ProgramCatalog(bottle: runner.bottle)
        isLocked = unlockedBottle != runner.bottle.id

        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == getpid() || front.map(isWine) == true ? nil : front
        hiddenMainWindows = NSApp.windows.filter { $0.isVisible && !($0 is ModePanel) && $0.level == .normal }
        buildPanels(on: screen)
        NSApp.activate()
        hiddenMainWindows.forEach { $0.orderOut(nil) }
        if isLocked { lock?.makeKeyAndOrderFront(nil) } else { raiseWine() }

        observe()
        startHelper()
        let current = session
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.session == current, self.isOn else { return }
                self.tick()
            }
        }
    }

    /// 맥으로 돌아간다. 윈도우 프로그램은 끄지 않고 숨기기만 한다.
    func leave(activating next: NSRunningApplication? = nil) {
        guard isOn else { return }
        isOn = false
        isLocked = false
        isStartOpen = false
        toast = nil
        ticker?.cancel()
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        helper?.stop()
        helper = nil
        wineApps.forEach { $0.hide() }
        closePanels()
        hiddenMainWindows.forEach { $0.orderFront(nil) }
        if next == nil {
            if let previousApp, !previousApp.isTerminated {
                NSApp.yieldActivation(to: previousApp)
                previousApp.activate(from: .current)
            } else {
                hiddenMainWindows.first?.makeKeyAndOrderFront(nil)
            }
        }
        hiddenMainWindows = []
        previousApp = nil
    }

    /// 앱을 끝낼 때 부른다. 숨긴 윈도우 창을 다시 보이게 해서 저장하지 않은 내용을 잃지 않게 한다.
    func shutDown() {
        helper?.stop()
        wineApps.forEach { $0.unhide() }
    }

    func unlock() {
        guard isLocked, let lock else { return }
        isLocked = false
        unlockedBottle = runner?.bottle.id
        let up = lock.frame.offsetBy(dx: 0, dy: lock.frame.height)
        let current = session
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            lock.animator().setFrame(up, display: true)
            lock.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                guard self.session == current, self.isOn else { return }
                lock.orderOut(nil)
                self.raiseWine()
            }
        }
    }

    func showLock() {
        guard isOn, !isLocked, let lock, let desktop else { return }
        setStart(open: false)
        isLocked = true
        lock.setFrame(desktop.frame, display: true)
        lock.alphaValue = 1
        NSApp.activate()
        lock.makeKeyAndOrderFront(nil)
    }

    func setStart(open: Bool) {
        guard isStartOpen != open else { return }
        isStartOpen = open
        if open {
            if let bottle = runner?.bottle { catalog = ProgramCatalog(bottle: bottle) }
            start?.makeKeyAndOrderFront(nil)
        } else {
            start?.orderOut(nil)
        }
    }

    // MARK: 프로그램과 창

    func run(_ program: BottleProgram) {
        guard let runner else { return }
        setStart(open: false)
        let started = Date(), current = session
        show("\(program.name) 여는 중…")
        Task {
            do {
                _ = try await Task.detached {
                    try runner.start(program.command, arguments: program.arguments) { code in
                        guard code != 0, Date().timeIntervalSince(started) < 10 else { return }
                        Task { @MainActor in
                            guard self.session == current else { return }
                            self.show("\(program.name)이(가) 오류로 끝났습니다(코드 \(code)).")
                        }
                    }
                }.value
            } catch {
                show(error.localizedDescription)
            }
        }
    }

    /// 작업 표시줄 버튼: 앞에 있는 창이면 최소화하고, 아니면 앞으로 가져온다.
    func toggle(_ window: BottleWindow) {
        if window.isFocused, !window.isMinimized, !NSApp.isActive {
            helper?.send(.minimize(window.id))
        } else {
            bring(window)
        }
    }

    func close(_ window: BottleWindow) {
        bring(window) // 저장할지 묻는 창이 뒤에 가려지지 않게 한다.
        helper?.send(.close(window.id))
    }

    private func bring(_ window: BottleWindow) {
        // macOS는 지금 활성인 앱이 양보해야만 다른 앱을 앞으로 보내 준다.
        NSApp.activate()
        helper?.send(.activate(window.id))
        let current = session
        Task {
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(150))
                guard session == current, isOn, !isLocked else { return }
                if let app = macApp(of: windows.first { $0.id == window.id } ?? window) {
                    activate(app)
                    keepDesktopBehind()
                    return
                }
            }
        }
    }

    private func activate(_ app: NSRunningApplication, all: Bool = false) {
        if app.isHidden { app.unhide() }
        NSApp.yieldActivation(to: app)
        app.activate(from: .current, options: all ? [.activateAllWindows] : [])
    }

    private var wineApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter(isWine)
    }

    private func isWine(_ app: NSRunningApplication) -> Bool {
        guard let engine = runner?.engine.directory.resolvingSymlinksInPath().path,
              let path = app.executableURL?.resolvingSymlinksInPath().path else { return false }
        return path.hasPrefix(engine + "/")
    }

    /// 윈도우 창 번호로는 맥의 어느 프로세스인지 알 수 없어, 화면에서 위치와 크기가 가장 비슷한 창을 찾는다.
    private func macApp(of window: BottleWindow) -> NSRunningApplication? {
        let wine = Dictionary(wineApps.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        let match = screenWindows(all: true).filter { wine[$0.pid] != nil }
            .map { ($0, abs($0.frame.minX - window.frame.minX) + abs($0.frame.minY - window.frame.minY)
                + abs($0.frame.width - window.frame.width) + abs($0.frame.height - window.frame.height)) }
            .min { $0.1 < $1.1 }
        guard let match, match.1 < 60 else { return nil }
        return wine[match.0.pid]
    }

    private func raiseWine() {
        wineApps.forEach { $0.unhide() }
        // 다른 맥 앱 뒤에 있던 윈도우 창까지 바탕화면 위로 올린다. 마지막으로 쓰던 창이 맨 앞에 온다.
        let current = session
        Task {
            try? await Task.sleep(for: .milliseconds(200)) // 숨겼던 창이 다시 나타날 때까지
            let order = screenWindows().map(\.pid)
            let apps = wineApps.filter { order.contains($0.processIdentifier) }
                .sorted { order.firstIndex(of: $0.processIdentifier)! > order.firstIndex(of: $1.processIdentifier)! }
            for app in apps {
                guard session == current, isOn, !isLocked else { return }
                NSApp.activate()
                activate(app, all: true)
                try? await Task.sleep(for: .milliseconds(120))
            }
            keepDesktopBehind()
        }
    }

    // MARK: 도우미

    private func startHelper() {
        guard let runner, let taskbar else { return }
        let height = Int(taskbar.frame.height), current = session
        Task {
            do {
                let helper = try await Task.detached {
                    try runner.startHelper { windows in
                        Task { @MainActor in self.update(windows, session: current) }
                    } onExit: {
                        Task { @MainActor in self.helperEnded(session: current) }
                    }
                }.value
                guard session == current, isOn else { return helper.stop() }
                self.helper = helper
                helper.send(.taskbar(height))
            } catch {
                show(error.localizedDescription)
            }
        }
    }

    private func update(_ new: [BottleWindow], session: Int) {
        guard session == self.session, isOn else { return }
        // EnumWindows의 순서는 앞뒤 순서라 계속 바뀐다. 작업 표시줄에서는 열린 순서를 지킨다.
        let known = windows.map(\.id)
        let opened = new.filter { !known.contains($0.id) }
        let first = helperFailures == 0 && !receivedWindows
        receivedWindows = true
        windows = known.compactMap { id in new.first { $0.id == id } } + opened
        if !first, !isLocked, let window = opened.first(where: { !$0.isMinimized }) {
            toast = nil
            bring(window)
        }
    }
    @ObservationIgnored private var receivedWindows = false

    private func helperEnded(session: Int) {
        guard session == self.session, isOn else { return }
        helper = nil
        windows = []
        helperFailures += 1
        guard helperFailures <= 3 else { return show("창 목록을 읽지 못합니다. 윈도우 모드를 껐다 켜 주세요.") }
        Task {
            try? await Task.sleep(for: .seconds(2))
            guard session == self.session, isOn else { return }
            startHelper()
        }
    }

    // MARK: 화면

    private func buildPanels(on screen: NSScreen) {
        receivedWindows = false
        let full = screen.frame, usable = screen.visibleFrame
        let height = max(Self.taskbarHeight, usable.minY - full.minY)
        let top = max(full.maxY - usable.maxY, screen.safeAreaInsets.top, 24)

        let desktop = ModePanel(frame: full, level: .normal, content: DesktopView().environment(self))
        desktop.onMouseDown = { [weak self] in
            self?.setStart(open: false)
            Task { self?.keepDesktopBehind() }
        }
        desktop.orderFrontRegardless()
        self.desktop = desktop

        var edges = [NSRect(x: full.minX, y: full.maxY - top, width: full.width, height: top)]
        if usable.minX > full.minX { // Dock이 왼쪽
            edges.append(NSRect(x: full.minX, y: full.minY, width: usable.minX - full.minX, height: full.height))
        }
        if usable.maxX < full.maxX { // Dock이 오른쪽
            edges.append(NSRect(x: usable.maxX, y: full.minY, width: full.maxX - usable.maxX, height: full.height))
        }
        covers = edges.map { edge in
            let offset = CGSize(width: full.minX - edge.minX, height: edge.maxY - full.maxY)
            let wallpaper = Wallpaper().frame(width: full.width, height: full.height).offset(offset)
                .frame(width: edge.width, height: edge.height, alignment: .topLeading).clipped()
            let panel = ModePanel(frame: edge, level: .modeBar, content: wallpaper)
            panel.orderFrontRegardless()
            return panel
        }

        let bar = NSRect(x: full.minX, y: full.minY, width: full.width, height: height)
        let taskbar = ModePanel(frame: bar, level: .modeBar, content: TaskbarView().environment(self))
        taskbar.orderFrontRegardless()
        self.taskbar = taskbar

        let size = NSSize(width: 600, height: min(620, full.height - height - top - 24))
        let menu = NSRect(x: full.midX - size.width / 2, y: bar.maxY + 12, width: size.width, height: size.height)
        let start = ModePanel(frame: menu, level: .modeStart, takesKeys: true, content: StartMenuView().environment(self))
        start.hasShadow = true
        start.onResignKey = { [weak self] in self?.setStart(open: false) }
        start.onKeyDown = { [weak self] event in
            guard event.keyCode == 53 else { return false } // Esc
            self?.setStart(open: false)
            return true
        }
        self.start = start

        let lock = ModePanel(frame: full, level: .modeLock, takesKeys: true, content: LockView().environment(self))
        lock.onKeyDown = { [weak self] event in
            if event.keyCode == 53 { self?.leave() } else { self?.unlock() }
            return true
        }
        lock.onMouseDown = { [weak self] in self?.unlock() }
        self.lock = lock
    }

    private func closePanels() {
        ([desktop, taskbar, start, lock] + covers).forEach { $0?.close() }
        desktop = nil
        taskbar = nil
        start = nil
        lock = nil
        covers = []
    }

    private func tick() {
        let date = Date()
        guard let desktop, let taskbar else { return }
        let list = screenWindows()
        let wine = Set(wineApps.map(\.processIdentifier))
        let screen = cocoaToScreen(desktop.frame)
        // 화면을 다 채운 윈도우 창(게임)이 있으면 막대를 치워 게임이 화면 전체를 쓰게 한다.
        let game = !isLocked && list.contains { wine.contains($0.pid) && $0.frame.contains(screen) }
        if game == taskbar.isVisible {
            for panel in covers + [taskbar] {
                if game { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
            }
            if game { setStart(open: false) }
        }
        if game { return }
        if Calendar.current.component(.minute, from: date) != Calendar.current.component(.minute, from: now) { now = date }
        keepDesktopBehind()
    }

    /// 바탕화면이 윈도우 창을 가리고 있으면 그 창들 바로 뒤로 보낸다.
    private func keepDesktopBehind() {
        guard isOn, let desktop else { return }
        let list = screenWindows()
        guard let mine = list.firstIndex(where: { $0.number == desktop.windowNumber }) else { return }
        let wine = Set(wineApps.map(\.processIdentifier))
        if let last = list[mine...].last(where: { wine.contains($0.pid) }) {
            desktop.order(.below, relativeTo: last.number)
        }
    }

    private struct ScreenWindow { let number: Int; let pid: pid_t; let frame: CGRect }

    /// 화면에 보이는 창은 앞에서 뒤 순서다. all이면 순서가 없다. 창 제목은 읽지 않으므로 화면 기록 권한이 필요 없다.
    private func screenWindows(all: Bool = false) -> [ScreenWindow] {
        let options: CGWindowListOption = all ? [.optionAll, .excludeDesktopElements]
            : [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard let number = info[kCGWindowNumber as String] as? Int,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return ScreenWindow(number: number, pid: pid, frame: frame)
        }
    }

    /// AppKit은 왼쪽 아래, 창 목록은 왼쪽 위가 원점이다.
    private func cocoaToScreen(_ rect: NSRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.maxY ?? rect.maxY
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    private func observe() {
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append((workspace, workspace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    guard let self, let app, app.processIdentifier != getpid(), !self.isWine(app),
                          app.activationPolicy == .regular else { return }
                    // Command+Tab 등으로 맥 앱을 고르면 맥으로 돌아간다.
                    self.leave(activating: app)
                }
            }))
        let center = NotificationCenter.default
        observers.append((center, center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenChanged() }
            }))
    }

    private func screenChanged() {
        guard isOn, let screen = NSScreen.screens.first, screen.frame != desktop?.frame else { return }
        let received = receivedWindows
        isStartOpen = false
        closePanels()
        buildPanels(on: screen)
        receivedWindows = received
        if isLocked { lock?.makeKeyAndOrderFront(nil) } else { raiseWine() }
    }

    private func show(_ message: String) {
        toast = message
        Task {
            try? await Task.sleep(for: .seconds(5))
            if toast == message { toast = nil }
        }
    }
}

extension NSWindow.Level {
    /// 메뉴 막대(24)와 Dock(20)보다 위
    static let modeBar = NSWindow.Level(NSWindow.Level.mainMenu.rawValue + 1)
    static let modeStart = NSWindow.Level(NSWindow.Level.mainMenu.rawValue + 2)
    static let modeLock = NSWindow.Level(NSWindow.Level.mainMenu.rawValue + 3)
}

/// 윈도우 모드의 화면 조각. 눌러도 앱을 앞으로 가져오지 않아 쓰던 윈도우 창이 초점을 잃지 않는다.
final class ModePanel: NSPanel {
    var onMouseDown: (() -> Void)?
    var onKeyDown: ((NSEvent) -> Bool)?
    var onResignKey: (() -> Void)?
    private let takesKeys: Bool

    init(frame: NSRect, level: NSWindow.Level, takesKeys: Bool = false, content: some View) {
        self.takesKeys = takesKeys
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        appearance = NSAppearance(named: .darkAqua)
        collectionBehavior = [.ignoresCycle, .fullScreenNone]
        contentView = FirstClickView(rootView: AnyView(content.ignoresSafeArea()))
        setFrame(frame, display: true)
    }

    override var canBecomeKey: Bool { takesKeys }
    override var canBecomeMain: Bool { false }
    // 메뉴 막대 자리까지 덮어야 하므로 화면 안으로 밀어 넣지 않게 한다.
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKeyDown?(event) == true { return }
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            NSApp.preventWindowOrdering()
            onMouseDown?()
        }
        super.sendEvent(event)
    }
}

private final class FirstClickView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
