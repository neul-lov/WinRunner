import AppKit
import Carbon.HIToolbox
import Core
import SwiftUI

struct ScreenWindow { let number: Int; let pid: pid_t; let layer: Int; let frame: CGRect }

/// 맥 화면을 윈도우처럼 바꾸는 모드.
///
/// 맥용 Wine은 모든 창을 한 바탕화면 창에 넣지 못한다. macOS 전체 화면 공간을 쓰면 Wine 창이 다른 공간에
/// 떠서 보이지 않는다. 그래서 화면을 채우는 테두리 없는 창을 바탕화면으로 깔고 Wine 창을 그 위에 둔다.
/// Dock과 메뉴 막대는 설정을 바꿔 숨기지 않고 더 높은 창으로 덮는다. 앱이 갑자기 꺼져도 되돌릴 것이 없다.
@MainActor @Observable
final class WindowsMode {
    enum Flyout: CaseIterable { case start, quick, calendar, tray }
    /// 윈도우를 끄는 단계. 앱에 닫으라고 하고 기다리는 동안에는 취소할 수 있다.
    enum Shutdown: Equatable { case closing([String]), final }

    static let taskbarHeight: CGFloat = 48

    let settings = ShellSettings()
    let status = SystemStatus()
    private(set) var isOn = false
    private(set) var isLocked = false
    private(set) var flyout: Flyout?
    /// Wine 창. 열린 순서
    private(set) var windows: [BottleWindow] = []
    /// 이 앱이 직접 그리는 창(파일 탐색기, 설정, 실행)
    private(set) var shellWindows: [ShellWindow] = []
    private(set) var focused: TaskWindow.ID?
    private(set) var catalog = ProgramCatalog()
    private(set) var icons: [String: NSImage] = [:]
    private(set) var now = Date()
    private(set) var toast: String?
    private(set) var shutdown: Shutdown?
    @ObservationIgnored private(set) var shutdownPanel: ModePanel?
    @ObservationIgnored private var forcesShutdown = false
    @ObservationIgnored private var toastTurn = 0
    @ObservationIgnored private(set) var toastPanel: ModePanel?
    @ObservationIgnored private var toastIsProgress = false
    /// 맥에 있거나 잠긴 동안 생긴 알림. 맥 화면에 띄우지 않고, 윈도우로 돌아오면 보여 준다.
    @ObservationIgnored private var heldToast: (message: String, seconds: Double)?
    /// 창을 숨기고 아이콘만 남긴 프로그램
    private(set) var tray: [TrayIcon] = []
    private(set) var trayImages: [TrayIcon.ID: NSImage] = [:]
    /// 맥에 다녀오는 동안 기억해 두는 트레이. 돌아와서 켠 도우미에 넘긴다.
    @ObservationIgnored private var knownTray: [TrayIcon] = []
    private(set) var switcher: (items: [TaskWindow], index: Int, layout: SwitcherLayout)?
    /// 창 전환 화면에 나오는 창 그림. 다음에 열 때 새 그림이 올 때까지 보여 주려고 남겨 둔다.
    var previews: [TaskWindow.ID: NSImage] = [:]
    /// 바탕화면과 탐색기가 다시 읽어야 할 때 올라간다.
    private(set) var filesVersion = 0
    /// 휴지통으로 옮긴 것. 한 번에 옮긴 것끼리 묶어, 마지막 것부터 되돌린다.
    var trashed: [[(trashed: URL, old: URL)]] = []
    /// 탐색기에서 복사하거나 잘라낸 파일. 맥 클립보드에도 함께 둔다(MacClipboard.swift).
    var clipboard: (urls: [URL], moving: Bool)? { didSet { publishClipboard(replacing: oldValue) } }
    /// 맥 클립보드의 번호: 탐색기가 마지막에 적은 것, 보틀에 복사해 둔 것, 나가는 파일에 표시한 것
    @ObservationIgnored var clipboardNumber = -1
    @ObservationIgnored var handedOver = -1
    @ObservationIgnored var markedNumber = -1
    /// 압축을 푸는 중인 파일. 취소하면 멈춘다.
    var unpacking: [URL: Task<URL, any Error>] = [:]
    @ObservationIgnored var shareWatch: MacShare.Watch?
    @ObservationIgnored var watchedFolder: URL?

    @ObservationIgnored private(set) var runner: WineRunner?
    @ObservationIgnored private(set) var helper: BottleHelper?
    @ObservationIgnored private var helperFailures = 0
    @ObservationIgnored private var receivedWindows = false
    @ObservationIgnored private var zOrder: [BottleWindow.ID] = []
    /// 쓰던 창이 겹친 순서(앞에서 뒤)와 맥 창 번호. 맥에 다녀오면 이대로 되돌린다.
    @ObservationIgnored private var stack: [(id: TaskWindow.ID, number: Int)] = []
    /// 돌아오면 다시 입력을 받을 창
    @ObservationIgnored private var resume: TaskWindow.ID?
    /// 되돌리는 중이거나 잠긴 동안에는 순서를 새로 적지 않는다.
    @ObservationIgnored private var isRestoring = false
    @ObservationIgnored private var restoreTurn = 0
    @ObservationIgnored private var missingSince: Date?
    /// 작업 표시줄에 놓인 순서. 도우미가 다시 시작해도 남는다.
    @ObservationIgnored private var barOrder: [BottleWindow.ID] = []
    @ObservationIgnored private var iconRequests: [Int: String] = [:]
    @ObservationIgnored private var askedIcons = Set<String>()
    /// Wine 창 번호와 맥 창 번호의 짝
    @ObservationIgnored private var links: [BottleWindow.ID: Int] = [:]
    @ObservationIgnored private var wine: [pid_t: NSRunningApplication] = [:]
    @ObservationIgnored private var session = 0
    @ObservationIgnored var openManager: () -> Void = {}
    @ObservationIgnored private var hiddenMainWindows: [NSWindow] = []
    @ObservationIgnored private var previousApp: NSRunningApplication?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var monitors: [Any] = []
    @ObservationIgnored private var hotKeys: [HotKey] = []
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var fastUntil = Date.distantPast
    @ObservationIgnored private var lastSlowWork = Date.distantPast
    @ObservationIgnored private(set) var isGaming = false
    @ObservationIgnored private var desktopHidden: [TaskWindow.ID]?
    @ObservationIgnored private(set) var desktop: ModePanel?
    @ObservationIgnored private(set) var taskbar: ModePanel?
    @ObservationIgnored private(set) var flyouts: [Flyout: ModePanel] = [:]
    @ObservationIgnored private(set) var lock: ModePanel?
    /// 창 전환 화면. 앞은 화면마다 하나씩 덮어 빈 곳을 누른 것을 받는 투명한 판이고, 마지막이 창 목록이다.
    @ObservationIgnored private(set) var switcherPanels: [ModePanel] = []
    @ObservationIgnored private var switcherTurn = 0
    @ObservationIgnored private var escapeKeys: [HotKey] = []
    @ObservationIgnored private var lockSwipe: Swipe?
    @ObservationIgnored private var tabKeys: [HotKey] = []
    @ObservationIgnored private var taskKey: HotKey?
    @ObservationIgnored private var keeperLink: TaskKeeperLink?
    /// 작업 관리자 지킴이 안에서만 있다. 그때 이 모드는 켜지지 않고 설정만 쓴다.
    @ObservationIgnored weak var keeper: TaskKeeper?
    /// 윈도우를 모두 끝내고 다시 켜는 중. 그동안에는 도우미가 스스로 되살아나지 않게 한다.
    @ObservationIgnored private var isRestartingWindows = false
    @ObservationIgnored private var covers: [ModePanel] = []
    /// 주 화면이 아닌 모니터를 덮는 배경. 맥 창이 거기에 남아 보이지 않게 한다.
    @ObservationIgnored private var sidePanels: [ModePanel] = []
    @ObservationIgnored private var screens: [NSRect] = []
    /// 세 손가락으로 다른 데스크탑에 가 있는 동안 원래 데스크탑에 남겨 둔 윈도우 바탕화면. 첫째가 주 화면이다.
    @ObservationIgnored private var parked: [ModePanel] = []
    @ObservationIgnored private var parkedObserver: NSObjectProtocol?
    @ObservationIgnored var reenter: () -> Void = {}
    @ObservationIgnored private var helperStarted = Date.distantPast
    @ObservationIgnored private var savedShell = Data()
    @ObservationIgnored private var savedOrder = Data()
    @ObservationIgnored private(set) lazy var titleBars = TitleBars(mode: self)

    var files: BottleFiles? { runner.map { BottleFiles(bottle: $0.bottle) } }

    // MARK: 켜고 끄기

    func enter(_ runner: WineRunner) {
        guard !isOn, shutdown != .final, let screen = NSScreen.screens.first else { return }
        let isNew = self.runner?.bottle.id != runner.bottle.id
        if isNew {
            savedShell = Data()
            savedOrder = Data()
            stack = []
            resume = nil
            barOrder = []
            desktopHidden = nil
            shellWindows.forEach { $0.close() }
            shellWindows = []
            icons = [:]
            knownTray = []
            trayImages = [:]
            clipboard = nil
            trashed = []
        }
        askedIcons = Set(icons.keys)
        iconRequests = [:]
        isOn = true
        session += 1
        self.runner = runner
        windows = []
        links = [:]
        zOrder = []
        helperFailures = 0
        engineDeaths = []
        isGaming = false
        isRestoring = true
        now = Date()
        catalog = ProgramCatalog(bottle: runner.bottle)
        status.refresh()
        findWine()
        isLocked = false

        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == getpid() || front.map(isWine) == true ? nil : front
        hiddenMainWindows = NSApp.windows.filter { $0.isVisible && !($0 is ModePanel) && !($0 is ShellWindow) && $0.level == .normal }
        NSApp.unhideWithoutActivation()
        buildPanels(on: screen)
        NSApp.activate()
        hiddenMainWindows.forEach { $0.orderOut(nil) }
        let depth = Dictionary(stack.enumerated().map { ($1.id, $0) }, uniquingKeysWith: min)
        shellWindows.filter { !$0.isMinimizedInMode }
            .sorted { depth[TaskWindow.shell($0).id] ?? .max > depth[TaskWindow.shell($1).id] ?? .max }.forEach { $0.orderFront(nil) }
        unpark()
        // 바탕화면이 맥을 덮은 뒤에 알린다. 먼저 알리면 윈도우 창이 잠깐 맥 위에 뜬다.
        ModeSignal.publish(windowsMode: true)

        // 윈도우 프로그램은 앱을 꺼도 계속 돌고 있다. 이 앱이 그리는 창도 끄기 전에 있던 대로 다시 연다.
        if isNew {
            restoreShell()
            restoreOrder()
        }
        // 창 번호는 숨겨도 그대로다. 전체 화면 게임으로 바로 돌아오면 다시 짝지을 틈이 없으므로 알던 짝을 이어 쓴다.
        for case (.wine(let id), let number) in stack { links[id] = number }
        raiseWine()

        observe()
        setInput(on: true)
        takeCommandTab()
        takeTaskKey()
        openShare()
        startHelper()
        showHeldToast()
        arriveFromMac()
        startLoop(now: true)
    }

    private func startLoop(now: Bool = false) {
        loop?.cancel()
        let current = session
        loop = Task { [weak self] in
            var first = now
            while let pause = self?.pause {
                if !first { try? await Task.sleep(for: .milliseconds(pause)) }
                first = false
                guard !Task.isCancelled, let self, self.session == current, self.isOn else { return }
                self.sync()
            }
        }
    }

    /// 맥으로 돌아간다. 윈도우 프로그램은 끄지 않고 숨기기만 한다.
    /// 보여 줄 맥 창이 없으면 이 앱도 숨긴다. 그래야 Command+Tab으로 다시 고른 것을 알 수 있다.
    /// parking이면 이 데스크탑에는 윈도우 바탕화면을 그대로 둔다. 세 손가락으로 다시 넘어오면 이어진다.
    func leave(activating next: NSRunningApplication? = nil, hiding: Bool = true, parking: Bool = false) {
        guard isOn else { return }
        if !parking { rememberOrder(screenWindows()) }
        isOn = false
        departToMac()
        ModeSignal.publish(windowsMode: false)
        isLocked = false
        CommandTab.giveBack()
        tabKeys.forEach { $0.remove() }
        tabKeys = []
        taskKey?.remove()
        taskKey = nil
        flyout = nil
        // 읽기 전에 나갔으면 돌아왔을 때 다시 보여 준다.
        if let toast, !toastIsProgress { heldToast = (toast, 8) }
        hideToast()
        clearTray()
        closeSwitcher()
        loop?.cancel()
        setInput(on: false)
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        helper?.stop()
        helper = nil
        findWine()
        wine.values.forEach { $0.hide() }
        shellWindows.forEach { $0.orderOut(nil) }
        if parking { park() }
        hideShutdownPanel()
        closePanels()
        // 잠금화면을 쓸어넘기는 도중에 나가면 투명하게 해 둔 창이 남는다.
        lockSwipe = nil
        (parked + shellWindows).forEach { $0.alphaValue = ModePanel.opaque }
        if !parking { hiddenMainWindows.forEach { $0.orderFront(nil) } }
        if next == nil, !parking {
            if let previousApp, !previousApp.isTerminated {
                NSApp.yieldActivation(to: previousApp)
                previousApp.activate(from: .current)
            } else {
                hiddenMainWindows.first?.makeKeyAndOrderFront(nil)
            }
        }
        if hiding, !parking, hiddenMainWindows.isEmpty { NSApp.hide(nil) }
        hiddenMainWindows = []
        previousApp = nil
    }

    // MARK: 세 손가락으로 데스크탑 넘기기

    /// 윈도우 바탕화면이 다른 데스크탑에 남아 있는지
    var isParkedElsewhere: Bool { parked.first?.isOnActiveSpace == false }

    private func park() {
        guard let desktop, let taskbar else { return }
        parked = [desktop, taskbar] + covers + sidePanels
        self.desktop = nil
        self.taskbar = nil
        covers = []
        sidePanels = []
        parkedObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.returnToParked() }
            }
    }

    /// 남겨 둔 바탕화면이 있는 데스크탑으로 넘어왔으면 윈도우로 돌아간다.
    func returnToParked() {
        guard !isOn, parked.first?.isOnActiveSpace == true else { return }
        reenter()
        if !isOn { unpark() } // 들어가지 못했으면 눌러도 반응 없는 바탕화면이 남지 않게 한다.
    }

    private func unpark() {
        parked.forEach { $0.close() }
        parked = []
        if let parkedObserver { NSWorkspace.shared.notificationCenter.removeObserver(parkedObserver) }
        parkedObserver = nil
    }

    /// 앱을 끝낼 때 부른다. 윈도우 프로그램은 숨은 채 계속 돌고, 다음에 윈도우 모드로 들어가면 다시 보인다.
    func shutDown() {
        ModeSignal.publish(windowsMode: false)
        saveShell()
        // 받다 만 파일이 다 받은 것처럼 남지 않게 지운다.
        for window in shellWindows { if case .browser(let model) = window.kind { model.stop() } }
        CommandTab.giveBack()
        helper?.stop()
        Archive.stop(Array(unpacking.values))
    }

    /// 이 앱이 그리는 창 하나를 다시 열 때 필요한 것
    private struct SavedWindow: Codable { var kind, value: String; var frame: NSRect; var isMinimized, isMaximized: Bool }
    private var shellKey: String { "shell.windows." + (runner?.bottle.id ?? "") }

    /// 앱이 갑자기 꺼져도 남도록 켜져 있는 동안에도 달라질 때마다 적는다.
    private func saveShell() {
        let list = shellWindows.compactMap { window -> SavedWindow? in
            let value: String
            switch window.kind {
            case .explorer(let model): value = model.folder.path
            case .browser(let model): value = WebAddress.site(of: model.address)
            case .settings: value = ""
            case .run, .tasks, .viewer, .password: return nil
            }
            return SavedWindow(kind: window.kind.name, value: value, frame: window.normalFrame, isMinimized: window.isMinimizedInMode, isMaximized: window.isMaximizedInMode)
        }
        guard runner != nil else { return }
        if let data = try? JSONEncoder().encode(list), data != savedShell {
            savedShell = data
            UserDefaults.standard.set(data, forKey: shellKey)
        }
        guard !isRestoring else { return } // 창을 다시 여는 도중의 순서로, 아직 읽지 않은 순서를 덮어쓰지 않는다.
        // 앱이 새 버전으로 바뀌며 다시 열려도 순서가 남게 한다. 윈도우 프로그램은 그대로 돌고 있어 창 번호가 같다.
        let shells = savedKinds
        let order = SavedOrder(stack: stack.compactMap { entry in
            switch entry.id {
            case .wine(let id): .init(wine: id, shell: nil, number: entry.number)
            case .shell: shells.firstIndex { TaskWindow.shell($0).id == entry.id }.map { .init(wine: nil, shell: $0, number: 0) }
            }
        }, bar: barOrder)
        if let data = try? JSONEncoder().encode(order), data != savedOrder {
            savedOrder = data
            UserDefaults.standard.set(data, forKey: orderKey)
        }
    }

    private struct SavedOrder: Codable {
        struct Entry: Codable { var wine: Int?, shell: Int?; var number: Int }
        var stack: [Entry], bar: [Int]
    }
    private var orderKey: String { "shell.order." + (runner?.bottle.id ?? "") }
    /// 다시 열 창. 실행 창과 작업 관리자, 보던 그림은 다시 열지 않는다.
    private var savedKinds: [ShellWindow] { shellWindows.filter { switch $0.kind { case .run, .tasks, .viewer, .password: false; default: true } } }

    private func restoreOrder() {
        guard let data = UserDefaults.standard.data(forKey: orderKey), let saved = try? JSONDecoder().decode(SavedOrder.self, from: data) else { return }
        let shells = savedKinds
        stack = WindowOrder.unique(saved.stack.compactMap { entry in
            if let id = entry.wine { return (.wine(id), entry.number) }
            guard let i = entry.shell, shells.indices.contains(i) else { return nil }
            return (TaskWindow.shell(shells[i]).id, shells[i].windowNumber)
        })
        resume = stack.first?.id
        barOrder = saved.bar
    }

    private func restoreShell() {
        guard let files, let data = UserDefaults.standard.data(forKey: shellKey),
              let list = try? JSONDecoder().decode([SavedWindow].self, from: data) else { return }
        for saved in list {
            let count = shellWindows.count
            switch saved.kind {
            case "explorer":
                let folder = URL(filePath: saved.value, directoryHint: .isDirectory)
                openExplorer(files.contains(folder) && FileManager.default.fileExists(atPath: folder.path) ? folder : nil)
            case "browser":
                let model = BrowserModel(mode: self)
                let site = WebAddress.site(of: saved.value) // 예전 버전이 적어 둔 주소에는 뒤쪽까지 들어 있다.
                if !site.isEmpty, site != WebAddress.site(of: BrowserModel.home.absoluteString) { model.open(site) }
                openShell(.browser(model))
            case "settings": openShell(.settings)
            default: continue
            }
            guard shellWindows.count > count, let window = shellWindows.last else { continue }
            window.restore(frame: saved.frame, maximized: saved.isMaximized)
            if saved.isMinimized { minimize(.shell(window)) }
        }
    }

    func unlock() {
        guard isLocked, let lock else { return }
        isLocked = false
        lockSwipe = nil
        setBackdrop(visible: true) // 쓸어넘기는 도중에 키를 눌러 풀면 치워 둔 바탕화면을 되돌린다.
        ModeSignal.publish(windowsMode: true)
        let up = lock.frame.offsetBy(dx: 0, dy: lock.frame.height)
        let current = session
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            lock.animator().setFrame(up, display: true)
            lock.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                guard self.session == current, self.isOn, !self.isLocked else { return }
                lock.orderOut(nil)
                self.raiseWine()
                self.showHeldToast()
            }
        }
    }

    /// 잠금화면을 두 손가락으로 왼쪽으로 쓸면 화면이 손가락을 따라가며 뒤의 맥이 보이고, 충분히 밀면 맥으로 돌아간다.
    private func scrollLock(_ event: NSEvent) {
        guard isLocked, let lock, let desktop, event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) {
            lockSwipe = Swipe()
            findWine()
            // 맥이 비치는 동안 새로 켜진 윈도우 창도 나오지 않게 모드까지 끈다.
            ModeSignal.publish(windowsMode: false)
            wine.values.forEach { $0.hide() } // 잠금을 풀면 raiseWine이 다시 보이게 한다.
            setBackdrop(visible: false)
        }
        guard lockSwipe != nil else { return }
        lockSwipe?.add(event.fingerX, event.scrollingDeltaY)
        let x = min(0, lockSwipe?.x ?? 0), home = desktop.frame
        lock.setFrameOrigin(NSPoint(x: home.minX + x, y: home.minY))
        guard event.phase.contains(.ended) || event.phase.contains(.cancelled) else { return }
        let leaving = event.phase.contains(.ended) && x < 0 && lockSwipe?.passed(150) == true, current = session
        lockSwipe = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            lock.animator().setFrame(leaving ? home.offsetBy(dx: -home.width, dy: 0) : home, display: true)
        } completionHandler: {
            MainActor.assumeIsolated {
                guard self.session == current, self.isOn, self.lockSwipe == nil else { return }
                if leaving, self.isLocked { self.leave() }
                self.setBackdrop(visible: true)
                if self.isOn { ModeSignal.publish(windowsMode: true) }
            }
        }
    }

    private func setBackdrop(visible: Bool) {
        let panels: [NSWindow?] = [desktop, taskbar] + covers + sidePanels + shellWindows + titleBars.bars.values.map(\.panel)
        panels.forEach { $0?.alphaValue = visible ? ModePanel.opaque : 0 }
    }

    func showLock() {
        guard isOn, !isLocked, let lock, let desktop else { return }
        closeFlyout()
        closePeek()
        if let toast, !toastIsProgress { heldToast = (toast, 8) }
        hideToast()
        now = Date()
        rememberOrder(screenWindows())
        isRestoring = true // 풀면 raiseWine이 되돌리고 끝낸다.
        isLocked = true
        lock.setFrame(desktop.frame, display: true)
        lock.alphaValue = ModePanel.opaque
        NSApp.activate()
        lock.makeKeyAndOrderFront(nil)
    }

    func toggle(_ kind: Flyout) {
        raiseTurn += 1
        let opening = flyout != kind
        closeFlyout()
        guard opening, isOn, !isLocked else { return }
        closePeek()
        if kind == .start, let bottle = runner?.bottle { catalog = ProgramCatalog(bottle: bottle) }
        status.refresh()
        if kind == .tray { placeTray() }
        flyout = kind
        flyouts[kind]?.makeKeyAndOrderFront(nil)
    }

    func closeFlyout() {
        guard let kind = flyout else { return }
        flyout = nil
        flyouts[kind]?.orderOut(nil)
    }

    // MARK: 프로그램

    func run(_ program: BottleProgram) {
        guard shutdown == nil else { return }
        raiseTurn += 1
        closeFlyout()
        if program.kind != .installed || catalog.installed.contains(program) {
            settings.recent = Array(([program.id] + settings.recent.filter { $0 != program.id }).prefix(6))
        }
        if program.command == BottleProgram.shell {
            switch program.arguments.first {
            case "explorer": openExplorer()
            case "browser": openShell(.browser(BrowserModel(mode: self)))
            case "steam": installSteam()
            case "tasks": openTasks()
            case "settings":
                if let bottle = runner?.bottle { catalog = ProgramCatalog(bottle: bottle) }
                openShell(.settings)
            default: break
            }
            return
        }
        guard let runner else { return }
        let started = Date(), current = session
        show("\(program.name) 여는 중…", progress: true)
        Task {
            do {
                _ = try await Task.detached {
                    try runner.start(program.command, arguments: program.arguments) { code, log in
                        guard code != 0, Date().timeIntervalSince(started) < 10 else { return }
                        let reason = FailureReason.find(in: log)
                        Task { @MainActor in
                            guard self.session == current else { return }
                            if code == 1, program.isDocument { return self.show("\(program.name): 이 형식을 여는 프로그램이 없습니다. 알맞은 윈도우 프로그램을 설치하면 열립니다.", seconds: 8) }
                            self.show("\(program.name)이(가) 오류로 끝났습니다(코드 \(code))." + (reason.map { "\n" + $0 } ?? ""),
                                      seconds: reason == nil ? 8 : 12)
                        }
                    }
                }.value
            } catch {
                show(error.localizedDescription)
            }
        }
    }

    private(set) var isInstallingSteam = false

    /// 스팀 공식 설치 파일을 받아 설치하고 바로 켠다.
    private func installSteam() {
        guard let runner, !isInstallingSteam else { return }
        let steam = BottleProgram(name: "Steam", kind: .installed, command: SteamInstall.program, arguments: [])
        if SteamInstall.isInstalled(in: runner.bottle) { return run(steam) }
        isInstallingSteam = true
        let work = begin("스팀을 받아 설치하는 중… 1분쯤 걸립니다.", name: "스팀 설치")
        showWork()
        Task {
            do {
                defer { end(work) }
                try await SteamInstall.run(runner)
                catalog = ProgramCatalog(bottle: runner.bottle)
                filesChanged()
                if isOn, self.runner?.bottle.id == runner.bottle.id { run(steam) }
                show("스팀을 켜는 중… 처음에는 업데이트를 받느라 몇 분 걸립니다.", seconds: 15)
            } catch {
                show("스팀을 설치하지 못했습니다. \(error.localizedDescription)", seconds: 12)
            }
            isInstallingSteam = false
        }
    }

    func open(_ file: URL) {
        guard let files else { return }
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder)
        if isFolder.boolValue { openExplorer(file) }
        else if Archive.opens(file) { unpack(file) }
        else if ViewerModel.Content(file) != nil, files.contains(file) { openShell(.viewer(ViewerModel(file: file, files: files))) }
        else { openInWindows(file) }
    }

    /// 윈도우가 정한 프로그램으로 연다.
    func openInWindows(_ file: URL) { if let files { run(BottleProgram(file: file, in: files)) } }

    func openExplorer(_ folder: URL? = nil) {
        guard let files else { return }
        openShell(.explorer(ExplorerModel(files: files, folder: folder ?? files.drive, mode: self)))
    }

    func openShell(_ kind: ShellWindow.Kind) {
        closeFlyout()
        switch kind {
        case .explorer, .browser, .viewer, .password: break // 여러 개를 열 수 있다.
        default: if let open = shellWindows.first(where: { $0.kind.name == kind.name }) { return bring(.shell(open)) }
        }
        guard let area = desktop.map({ workArea(in: $0.frame) }) else { return }
        let window = ShellWindow(kind: kind, area: area, offset: CGFloat(shellWindows.count % 6) * 28, mode: self)
        shellWindows.append(window)
        bring(.shell(window))
    }

    // MARK: 작업 관리자

    /// 게임이 멈춰 있어도 열려야 하므로 Wine의 답을 기다리는 일은 하지 않는다.
    func openTasks() {
        guard isOn, !isLocked, shutdown != .final, let runner else { return }
        closeSwitcher()
        if let open = shellWindows.first(where: { $0.kind.name == "tasks" }) { return bring(.shell(open)) }
        openShell(.tasks(TaskManagerModel(runner: runner, mode: self)))
        // 게임이 마우스를 붙잡은 채 멈췄으면 커서가 움직이지 않는다.
        if isCovered { CGAssociateMouseAndMouseCursorPosition(1) }
    }

    /// 전체 화면 게임이 우리 창을 가리는 높이에 있는지. 방금 켜진 게임은 isGaming이 아직 아닐 수 있어 화면을 직접 본다.
    private var isCovered: Bool {
        isGaming || screenWindows().contains { wine[$0.pid] != nil && $0.layer > NSWindow.Level.modeFlyout.rawValue }
    }

    /// 이 앱의 창이 있어야 할 높이. 작업 관리자는 '항상 위'인 게임도 덮는다.
    private func level(of window: ShellWindow, overGame: Bool) -> NSWindow.Level {
        if case .tasks = window.kind { return overGame ? .modeSwitcher : settings.tasksOnTop ? .modeOnTop : .modeWindow }
        return overGame ? .modeOverGame : .modeWindow
    }

    func placeLevels() { shellWindows.forEach { $0.level = level(of: $0, overGame: $0.isOverGame) } }

    var isHelperReady: Bool { helper != nil && receivedWindows }
    var gameWindows: Set<BottleWindow.ID> { Set(fullScreenWindows) }

    /// 창을 띄운 프로세스. 짝을 아는 창만 나온다.
    func windowOwners() -> [BottleWindow.ID: pid_t] {
        let pids = Dictionary(screenWindows().map { ($0.number, $0.pid) }, uniquingKeysWith: { a, _ in a })
        return links.compactMapValues { pids[$0] }
    }

    /// 이 윈도우의 프로그램과 Wine을 모두 바로 끝내고 다시 켠다. Wine까지 멈췄을 때 쓴다.
    /// reason은 엔진이 죽어서 하는 것일 때의 알림이고, 그때 reopens가 false면 치우기만 한다.
    func restartWindows(because reason: String? = nil, reopens: Bool = true) {
        guard isOn, shutdown == nil, !isRestartingWindows, let runner else { return }
        isRestartingWindows = true
        show(reason ?? "윈도우를 모두 끝내는 중…", seconds: 60, progress: true)
        Task {
            let failed = await Task.detached { () -> Bool in do { try runner.forceStop(); return false } catch { return true } }.value
            isRestartingWindows = false
            forgetPrograms()
            show(failed ? "끝나지 않는 윈도우 프로그램이 있습니다. 맥을 다시 시작해야 할 수 있습니다." : reason ?? "윈도우를 모두 끝냈습니다. 다시 켜는 중입니다.", seconds: reason == nil ? 8 : 12)
            helperFailures = 0
            if reason == nil { engineDeaths = [] }
            if reopens, isOn, helper == nil, shutdown == nil { startHelper() }
        }
    }

    /// 윈도우 프로그램이 모두 끝났을 때, 다시 켠 것에 옛 순서와 트레이를 잇지 않게 한다.
    private func forgetPrograms() {
        barOrder = []
        knownTray = []
    }

    func shellClosed(_ window: ShellWindow) {
        if let keeper { return keeper.closed() }
        shellWindows.removeAll { $0 === window }
        let id = TaskWindow.shell(window).id
        previews[id] = nil
        quitIfDone() // 파일을 받던 인터넷 창을 닫으면 받기도 그만둔다.
        stack.removeAll { $0.id == id }
        desktopHidden?.removeAll { $0 == id }
        refreshSwitcher()
        refreshPeek()
        returnToGame()
    }

    /// 전체 화면 게임 위에 띄운 창을 모두 치웠으면 하던 게임으로 돌아간다.
    private func returnToGame() {
        guard isOn, !isLocked, !shellWindows.contains(where: \.isOverGame),
              let game = windows.first(where: { fullScreenWindows.contains($0.id) }) else { return }
        bring(game)
    }

    // MARK: 종료

    /// 진짜 윈도우의 '시스템 종료'처럼 이 윈도우에서 도는 것을 모두 끄고 앱도 끝낸다.
    /// 1. 열린 창에 닫으라고 한다(닫기 단추와 같다). 저장할지 묻는 앱이 있으면 답할 때까지 기다린다. 아직 취소할 수 있다.
    /// 2. 화면을 덮고 스팀을 스스로 끝나게 한 뒤, 남은 것을 Wine과 함께 끝낸다.
    func shutDownWindows() {
        guard isOn, shutdown == nil, let runner else { return }
        if isLocked { unlock() }
        closeFlyout()
        closeSwitcher()
        hideToast()
        forcesShutdown = false
        shutdown = .closing([])
        showShutdownPanel()
        let current = session
        Task {
            guard await closeWindows(runner, session: current) else { return cancelShutdown() }
            shutdown = .final
            showShutdownPanel()
            do {
                try await Task.detached {
                    runner.quitSteam()
                    try runner.forceStop()
                }.value
            } catch {
                shutdown = nil
                hideShutdownPanel()
                helperFailures = 0
                if isOn, helper == nil { startHelper() }
                return show("끝나지 않는 윈도우 프로그램이 있습니다. 다시 종료해 주세요.", seconds: 10)
            }
            // 끈 컴퓨터를 켜면 창이 없는 것처럼, 이 앱의 창과 적어 둔 순서도 비운다.
            isRestoring = false
            shellWindows.forEach { $0.close() }
            stack = []
            barOrder = []
            NSApp.terminate(nil)
        }
    }

    func cancelShutdown() {
        guard shutdown != .final else { return }
        shutdown = nil
        hideShutdownPanel()
    }

    /// 답을 기다리지 않고 끈다.
    func forceShutdown() { forcesShutdown = true }

    /// 끝까지 닫혔거나 그냥 끄라고 하면 true, 취소했으면 false
    private func closeWindows(_ runner: WineRunner, session current: Int) async -> Bool {
        var asked: Set<String>?, started = Date()
        while !forcesShutdown {
            guard shutdown != nil, session == current else { return false }
            // 아직 창 목록을 받지 못했으면 저장할 것이 있는지 알 수 없으므로 기다린다.
            if receivedWindows, isOn, asked == nil {
                let open = ShutdownCheck.mainWindows(windows)
                asked = Set(open.map { WineRunner.fileName($0.executable) })
                open.forEach { helper?.send(.close($0.id)) }
                started = Date()
            }
            if let asked, receivedWindows {
                let running = await Task.detached { runner.runningPrograms() }.value
                guard shutdown != nil, session == current else { return false }
                let check = ShutdownCheck(windows: windows, asked: asked, running: running, elapsed: Date().timeIntervalSince(started))
                // 받던 파일이 있으면 끊어도 되는지 사람이 정한다.
                let names = check.blocking.map(\.title) + (isDownloading ? ["인터넷(파일을 받는 중)"] : []) + works.map(\.name)
                if check.isDone, names.isEmpty { return true }
                // 맥으로 나가면 저장할지 묻는 창에 답할 수 없다. 잃는 것이 없게 그만둔다.
                if !isOn, !names.isEmpty { return false }
                if shutdown != .closing(names) { shutdown = .closing(names) }
            } else if !isOn { return false }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return shutdown != nil
    }

    private func showShutdownPanel() {
        hideShutdownPanel()
        guard isOn, let full = desktop?.frame, let shutdown else { return }
        let size = ShutdownView.card
        let card = NSRect(x: full.midX - size.width / 2, y: full.minY + (taskbar?.frame.height ?? 0) + 12, width: size.width, height: size.height)
        // 묻는 창에 답할 수 있게, 기다리는 동안에는 화면 아래에 작게 띄운다.
        let panel = ModePanel(frame: shutdown == .final ? full : card, level: .modeSwitcher, content: ShutdownView().environment(self))
        panel.orderFrontRegardless()
        shutdownPanel = panel
    }

    private func hideShutdownPanel() {
        let old = shutdownPanel
        shutdownPanel = nil
        old?.orderOut(nil)
        Task { old?.close() } // 누른 것을 처리하는 중인 판이 바로 사라지지 않게 한다.
    }

    /// 닫히지 않는 프로그램을 바로 끝낸다. Wine에 부탁하면 함께 멈춰 있을 수 있어 작업 관리자처럼 맥에서 직접 끝낸다.
    func kill(_ executable: String) {
        guard let runner else { return }
        Task {
            let monitor = TaskMonitor(runner: runner)
            let window = windows.filter { $0.executable.caseInsensitiveCompare(executable) == .orderedSame }
            let groups = TaskGroup.make(TaskGroup.settle(await monitor.sample().processes, windows: window), windows: window, hung: [], owners: [:], games: [:])
            guard let group = groups.first(where: { $0.processes.contains { $0.path.caseInsensitiveCompare(executable) == .orderedSame } }) else {
                return show("끝낼 프로그램을 찾지 못했습니다. 작업 관리자(Command+Shift+Esc)에서 골라 끝내 보세요.", seconds: 10)
            }
            if !(await monitor.end(group.processes.map(\.id))).isEmpty { show("끝내지 못했습니다. 작업 관리자(Command+Shift+Esc)에서 '윈도우 모두 끝내기'를 눌러 보세요.", seconds: 10) }
        }
    }

    /// 윈도우 프로그램이 연 인터넷 주소를 인터넷 창으로 보여 준다.
    /// 맥에 가 있는 동안 온 주소도 돌아왔을 때 열 수 있게 앱이 켜져 있는 내내 열어 둔다.
    @ObservationIgnored private var webLinks: WebLinks?

    private func openLinks() {
        // 게임의 계정 연결은 로그인 페이지를 열고 기다린다. 전체 화면이라고 미루면 게임이 먼저 포기하므로 게임 위에 바로 띄운다.
        guard let runner, !isLocked else { return }
        if webLinks?.bottle.id != runner.bottle.id { webLinks = WebLinks(bottle: runner.bottle) }
        webLinks?.take().forEach { openPage($0, isFromProgram: true) }
    }

    /// 인터넷 창이 파일을 받는 중인지. 앱을 다시 열면 받던 것이 끊긴다.
    var isDownloading: Bool { !downloading.isEmpty }

    /// 모든 인터넷 창이 지금 받고 있는 파일
    var downloading: Set<URL> {
        Set(shellWindows.flatMap { window -> [URL] in
            guard case .browser(let model) = window.kind else { return [] }
            return model.items.filter { $0.state == .running }.map(\.file)
        })
    }

    /// 윈도우 프로그램이 연 것만 isFromProgram을 켠다. 그 창의 페이지는 프로그램이 기다리는 포트에 요청을 보낼 수 있다.
    func openPage(_ url: URL, isFromProgram: Bool = false) {
        let model = BrowserModel(mode: self, isFromProgram: isFromProgram)
        model.load(url)
        openShell(.browser(model))
    }

    func filesChanged() { filesVersion += 1 }

    func attempt(_ work: () throws -> Void) {
        do { try work() } catch { show(error.localizedDescription) }
        filesChanged()
    }

    /// 맥에서 파일을 골라 보틀 안으로 복사한다. 실행하지는 않는다.
    func importFromMac(into folder: URL) {
        guard files != nil else { return }
        let picker = NSOpenPanel()
        picker.allowsMultipleSelection = true
        picker.canChooseDirectories = true
        picker.message = "윈도우로 복사할 파일을 고르세요. 원본은 그대로 남습니다."
        picker.prompt = "복사"
        picker.level = .modeFlyout
        NSApp.activate()
        picker.begin { response in
            guard response == .OK else { return }
            let urls = picker.urls
            self.importFromMac(urls, into: folder)
        }
    }

    func importFromMac(_ urls: [URL], into folder: URL) {
        guard let files else { return }
        let work = begin("복사하는 중…", name: "파일 복사")
        showWork()
        Task {
            do {
                defer { end(work) }
                let report = try await Task.detached { try files.importFromMac(urls, into: folder) }.value
                show(report.message, seconds: report.renamed.isEmpty && report.skipped.isEmpty ? 5 : 15)
            } catch {
                show(error.localizedDescription)
            }
            filesChanged()
        }
    }

    // MARK: 도중에 끊으면 안 되는 일

    /// 파일 복사나 스팀 설치. 앱이 도중에 꺼지면 반쪽만 남는다.
    struct Work: Identifiable { let id = UUID(); let text, name: String }
    private(set) var works: [Work] = []
    /// 하던 일이 모두 끝나면 앱도 끝낸다.
    @ObservationIgnored private var quitsAfterWork = false
    @ObservationIgnored private var abandonsWork = false

    /// 지금 앱을 다시 열면 끊기는 일이 있는지
    var isBusy: Bool { isDownloading || !works.isEmpty }

    func begin(_ text: String, name: String) -> Work.ID {
        let work = Work(text: text, name: name)
        works.append(work)
        return work.id
    }

    func end(_ id: Work.ID) {
        works.removeAll { $0.id == id }
        quitIfDone()
    }

    /// '끝나면 종료'를 골랐으면 남은 일이 없을 때 끝낸다.
    func quitIfDone() {
        guard !isBusy, quitsAfterWork else { return }
        quitsAfterWork = false
        Task { NSApp.terminate(nil) } // 결과를 알리는 일까지 마친 뒤에
    }

    /// 하는 중인 일을 알리는 글. 다른 알림이 덮거나 창이 떠도 끝날 때까지 다시 보여 준다.
    func showWork() { if let work = works.last { show(work.text, seconds: 3600, progress: true) } }

    /// 일이 끝나 창으로 결과를 보여 줄 때는 알리는 글을 치운다.
    func hideWork() { if toastIsProgress { works.isEmpty ? hideToast() : showWork() } }

    /// 앱을 끝내려 할 때 하던 일이 있으면 어떻게 할지 묻는다. 끝내지 말아야 하면 true.
    func waitsForWork() -> Bool {
        guard isBusy, shutdown != .final, !abandonsWork else { return false }
        let alert = NSAlert()
        alert.messageText = "\(works.last?.name ?? "파일 받기") 작업이 아직 끝나지 않았습니다."
        alert.informativeText = works.isEmpty ? "지금 종료하면 받던 파일은 지워집니다." : "지금 종료하면 일부만 남을 수 있습니다."
        alert.addButton(withTitle: "끝나면 종료")
        alert.addButton(withTitle: "지금 종료")
        alert.addButton(withTitle: "취소")
        // 윈도우 바탕화면은 보통 창보다 위에 있어, 그대로 두면 묻는 창이 가려진 채 앱이 멈춘 것처럼 된다.
        if isOn { alert.window.level = .modeSwitcher }
        #if DEBUG
        SelfTest.dim(alert.window)
        #endif
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            quitsAfterWork = isBusy // 묻는 사이에 끝났으면 바로 종료한다.
            return quitsAfterWork
        case .alertSecondButtonReturn:
            abandonsWork = true
            return false
        default:
            quitsAfterWork = false
            return true
        }
    }

    // MARK: 트레이

    private func updateTray(_ new: [TrayIcon]) {
        if tray != new { tray = new }
        knownTray = new
        trayImages = trayImages.filter { id, _ in new.contains { $0.id == id } }
        if new.isEmpty, flyout == .tray { closeFlyout() }
        placeTray()
    }

    private func clearTray() {
        tray = []
    }

    private func placeTray() {
        guard let panel = flyouts[.tray], let taskbar else { return }
        let size = TrayView.size(count: tray.count)
        panel.setFrame(NSRect(x: taskbar.frame.maxX - size.width - 12, y: taskbar.frame.maxY + 12, width: size.width, height: size.height), display: true)
    }

    /// 숨은 프로그램의 아이콘을 누른다. 창을 다시 띄우거나 메뉴를 여는 것은 그 프로그램이 한다.
    /// 한 번 눌러야 나오는 프로그램과 두 번 눌러야 나오는 프로그램이 있어, 한 번 누른 뒤에는 잠깐 더 열어 둔다.
    func press(_ icon: TrayIcon, right: Bool, clicks: Int, at mouse: NSPoint) {
        raiseTurn += 1
        desktopHidden = nil
        helper?.send(.tray(icon.id, right: right, clicks: clicks, flipped(NSRect(origin: mouse, size: .zero)).origin))
        wake()
        findWine()
        let current = session, turn = raiseTurn, before = Set(screenWindows().map(\.number))
        if right || clicks > 1 { closeFlyout() }
        Task {
            let start = Date()
            for _ in 0..<25 {
                try? await Task.sleep(for: .milliseconds(60))
                guard session == current, turn == raiseTurn, isOn, !isLocked else { return }
                // 다시 나온 창은 새로 열린 창으로 보고 앞으로 가져온다. 메뉴는 목록에 없으므로 여기서 그 프로그램을 활성으로 만든다.
                // 그러지 않으면 메뉴 바깥을 눌러도 메뉴가 닫히지 않는다.
                if right, let menu = screenWindows().first(where: { wine[$0.pid] != nil && !before.contains($0.number) }), let app = wine[menu.pid] {
                    NSApp.activate()
                    activate(app)
                    return
                }
                if !right, Date().timeIntervalSince(start) > NSEvent.doubleClickInterval, flyout == .tray { closeFlyout() }
            }
        }
    }

    // MARK: 아이콘

    static func iconKey(_ path: String, _ index: Int) -> String { "\(path.lowercased())|\(index)" }

    func requestIcon(_ path: String, _ index: Int) {
        let key = Self.iconKey(path, index)
        guard let helper, !askedIcons.contains(key) else { return }
        askedIcons.insert(key)
        var full = path
        for (name, value) in ["%systemroot%": "C:\\windows", "%windir%": "C:\\windows", "%programfiles%": "C:\\Program Files",
                              "%programfiles(x86)%": "C:\\Program Files (x86)", "%programdata%": "C:\\ProgramData"] {
            full = full.replacingOccurrences(of: name, with: value, options: .caseInsensitive)
        }
        lastRequest += 1
        let request = lastRequest
        iconRequests[request] = key
        helper.send(.icon(request: request, index: index, path: full))
    }

    @ObservationIgnored private var lastRequest = 0

    private func received(_ icon: BottleIcon, request: Int) {
        guard let key = iconRequests.removeValue(forKey: request), let image = Self.image(icon) else { return }
        icons[key] = image
    }

    private static func image(_ icon: BottleIcon) -> NSImage? {
        guard let provider = CGDataProvider(data: icon.pixels as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.first.rawValue).union(.byteOrder32Little)
        guard let image = CGImage(width: icon.side, height: icon.side, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: icon.side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info,
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: icon.side, height: icon.side))
    }

    // MARK: 창

    /// 작업 표시줄과 창 전환에 나오는 모든 창
    var taskWindows: [TaskWindow] {
        windows.filter { !$0.isDialog }.map(TaskWindow.wine) + shellWindows.map(TaskWindow.shell)
    }

    // MARK: 작업 표시줄 미리보기

    /// 작업 표시줄의 단추에 마우스를 올렸을 때 그 위에 나오는 창 그림
    private(set) var peek: (items: [TaskWindow], layout: SwitcherLayout)?
    @ObservationIgnored private(set) var peekPanel: ModePanel?
    @ObservationIgnored private var peekX: CGFloat = 0
    @ObservationIgnored private var peekTurn = 0
    @ObservationIgnored private var peekAsked = Date.distantPast

    /// 단추에 마우스가 들어오거나 나갔을 때. 지나가기만 할 때는 뜨지 않게 잠깐 기다리고, 이미 떠 있으면 바로 바꾼다.
    func hover(_ windows: [TaskWindow], x: CGFloat, inside: Bool) {
        peekTurn += 1
        let turn = peekTurn, wait = !inside ? 250 : peek == nil ? 400 : 60
        Task {
            try? await Task.sleep(for: .milliseconds(wait))
            guard turn == peekTurn else { return }
            if inside, !windows.isEmpty { showPeek(windows, x: x) } else { closePeek() }
        }
    }

    /// 미리보기 위에 마우스가 있는 동안에는 닫지 않는다.
    func hoverPeek(inside: Bool) { if inside { peekTurn += 1 } else { hover([], x: 0, inside: false) } }

    func closePeek() {
        peekTurn += 1
        guard peek != nil else { return }
        peek = nil
        let old = peekPanel
        peekPanel = nil
        old?.orderOut(nil)
        Task { old?.close() } // 누른 것을 처리하는 중인 판이 바로 사라지지 않게 한다.
        if switcher == nil { runner.map { Previews(bottle: $0.bottle) }?.clear() }
    }

    func showPeek(_ windows: [TaskWindow], x: CGFloat) {
        guard isOn, !isLocked, !isGaming, flyout == nil, switcher == nil, shutdown == nil, let desktop, let taskbar else { return closePeek() }
        for case .shell(let window) in windows where !window.isMinimizedInMode { previews[.shell(window.id)] = Previews.capture(window) }
        let screen = desktop.frame
        let layout = SwitcherLayout(aspects: windows.map(aspect), in: CGSize(width: screen.width - 24, height: screen.height * 0.6), height: 120, padding: 12)
        peek = (windows, layout)
        peekX = x
        let left = max(screen.minX + 12, min(screen.minX + x - layout.size.width / 2, screen.maxX - layout.size.width - 12))
        let frame = NSRect(origin: NSPoint(x: left, y: taskbar.frame.maxY + 8), size: layout.size)
        if let peekPanel { peekPanel.setFrame(frame, display: true) } else {
            let panel = ModePanel(frame: frame, level: .modeFlyout, content: PeekView().environment(self))
            panel.hasShadow = true
            panel.orderFrontRegardless()
            peekPanel = panel
            peekAsked = .distantPast
        }
        guard Date().timeIntervalSince(peekAsked) > 1, let source = runner.map({ Previews(bottle: $0.bottle) }) else { return }
        // 한 번 부탁하면 모든 창의 그림이 오므로, 옆 단추로 옮겨 갈 때마다 다시 부탁하지 않는다.
        peekAsked = Date()
        source.ask()
        let asked = peekAsked, current = session
        Task {
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(30))
                guard peek != nil, asked == peekAsked, session == current else { return }
                source.take().forEach { previews[.wine($0)] = $1 }
            }
        }
    }

    /// 보던 창이 닫히면 남은 것만 보여 준다.
    private func refreshPeek() {
        guard let old = peek else { return }
        let live = taskWindows, items = old.items.compactMap { item in live.first { $0.id == item.id } }
        if items.isEmpty { closePeek() } else if items.count != old.items.count { showPeek(items, x: peekX) }
    }

    // MARK: 붙을 자리

    @ObservationIgnored private var hintPanel: (snap: Snap, panel: ModePanel)?

    /// 끌던 창을 지금 놓으면 붙을 자리를 비춰 준다.
    func hint(_ snap: Snap?) {
        guard hintPanel?.snap != snap else { return }
        let old = hintPanel?.panel
        hintPanel = nil
        if let snap, let desktop {
            let frame = flipped(snap.frame(in: flipped(workArea(in: desktop.frame)))).insetBy(dx: 6, dy: 6), theme = settings.theme
            let panel = ModePanel(frame: frame, level: .modeOnTop, content: RoundedRectangle(cornerRadius: 8).fill(theme.accent.opacity(0.22))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(theme.accent.opacity(0.7), lineWidth: 2) })
            panel.ignoresMouseEvents = true
            panel.orderFrontRegardless()
            hintPanel = (snap, panel)
        }
        old?.close()
    }

    /// 작업 표시줄 버튼: 앞에 있는 창이면 최소화하고, 아니면 앞으로 가져온다.
    func toggle(_ window: TaskWindow) {
        closeFlyout()
        if focused == window.id { minimize(window) } else { bring(window) }
    }

    func minimize(_ window: TaskWindow) {
        switch window {
        case .wine(let w): helper?.send(.minimize(w.id))
        case .shell(let w):
            if !w.isMinimizedInMode { previews[window.id] = Previews.capture(w) } // 화면에서 빼면 인터넷 창의 내용이 사라질 수 있다.
            w.isMinimizedInMode = true
            w.orderOut(nil)
            wake()
            returnToGame()
        }
    }

    func bring(_ window: TaskWindow) {
        raiseTurn += 1
        desktopHidden = nil
        switch window {
        case .wine(let w): bring(w)
        case .shell(let w):
            w.isMinimizedInMode = false
            w.level = level(of: w, overGame: isGaming || (w.kind.name == "tasks" && isCovered))
            NSApp.activate()
            w.makeKeyAndOrderFront(nil)
            wake()
        }
    }

    func close(_ window: TaskWindow) {
        switch window {
        case .wine(let w): close(w)
        case .shell(let w): w.close()
        }
    }

    func close(_ window: BottleWindow) {
        bring(window) // 저장할지 묻는 창이 뒤에 가려지지 않게 한다.
        helper?.send(.close(window.id))
    }

    func toggleMaximize(_ window: BottleWindow) {
        helper?.send(window.isMaximized ? .restore(window.id) : .maximize(window.id))
        wake()
    }

    /// 제목 줄이 위쪽 덮개나 작업 표시줄 밑으로 들어가 다시 잡지 못하는 일이 없게 한다. 화면 왼쪽 위에서 잰 좌표다.
    func clamped(_ origin: CGPoint) -> CGPoint {
        guard let desktop else { return origin }
        let area = flipped(workArea(in: desktop.frame))
        return CGPoint(x: origin.x.rounded(), y: min(max(origin.y, area.minY), area.maxY - 30).rounded())
    }

    func place(_ window: BottleWindow, _ snap: Snap) {
        guard let desktop else { return }
        if snap == .full, window.canMaximize { return helper?.send(.maximize(window.id)) ?? () }
        var frame = snap.frame(in: flipped(workArea(in: desktop.frame)))
        // 윈도우가 아는 창 크기에는 화면에 그리지 않는 테두리가 들어 있어 그만큼 더한다.
        if !window.isMaximized, let number = links[window.id], let real = screenWindows().first(where: { $0.number == number })?.frame {
            frame = CGRect(x: frame.minX + window.frame.minX - real.minX, y: frame.minY + window.frame.minY - real.minY,
                           width: frame.width + window.frame.width - real.width, height: frame.height + window.frame.height - real.height)
        }
        helper?.send(.place(window.id, frame))
        wake()
    }

    func snapFocused(_ snap: Snap) {
        switch taskWindows.first(where: { $0.id == focused }) {
        case .wine(let w): place(w, snap)
        case .shell(let w): w.place(snap)
        case nil: break
        }
    }

    /// 끌던 창을 놓은 자리가 화면 끝이면 붙일 곳
    func snap(at mouse: NSPoint) -> Snap? {
        guard let desktop else { return nil }
        let full = desktop.frame, area = workArea(in: full)
        let top = mouse.y > full.maxY - (full.height * 0.2), bottom = mouse.y < full.minY + full.height * 0.2
        if mouse.x <= full.minX + 6 { return top ? .topLeft : bottom ? .bottomLeft : .left }
        if mouse.x >= full.maxX - 6 { return top ? .topRight : bottom ? .bottomRight : .right }
        return mouse.y >= area.maxY - 4 ? .full : nil
    }

    func showDesktop() {
        raiseTurn += 1
        closeFlyout()
        if let hidden = desktopHidden {
            // 맨 앞에 있던 창을 마지막에 가져와야 다시 맨 앞에 온다.
            for id in hidden.reversed() { taskWindows.first { $0.id == id }.map(bring) }
            desktopHidden = nil
        } else {
            minimizeAll()
        }
    }

    /// 바탕화면의 빈 곳을 눌렀을 때. 열려 있던 메뉴를 닫으려고 누른 것이면 창은 그대로 둔다.
    func desktopClicked() {
        if !clickClosedFlyout { minimizeAll() }
    }

    @ObservationIgnored private var clickClosedFlyout = false

    /// 열린 창을 모두 최소화한다. 작업 표시줄 끝의 '바탕화면 보기'를 누르면 되돌아온다.
    private func minimizeAll() {
        let visible = frontToBack().filter { !$0.isMinimized }
        guard !visible.isEmpty, !isLocked else { return }
        raiseTurn += 1
        visible.forEach(minimize)
        // Wine 창은 조금 뒤에 최소화된다. 그 사이 또 눌러도 먼저 치운 창을 잊지 않는다.
        let hidden = desktopHidden ?? []
        desktopHidden = hidden + visible.map(\.id).filter { !hidden.contains($0) }
    }

    /// 창을 앞으로 부르는 동안 키보드를 잠시 빌린 윈도우 프로그램
    @ObservationIgnored private var lender: (turn: Int, pid: pid_t)?

    func bring(_ window: BottleWindow) {
        // 다른 데스크탑에 있을 때 앞으로 부르면 창이 그 데스크탑으로 따라간다.
        guard desktop?.isOnActiveSpace != false else { return sync() }
        // 창이 잇달아 뜨면 이 앱이 이미 앞에 있으므로 처음에 빌린 것을 이어받는다.
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let owner = front.flatMap { wine[$0] == nil ? nil : $0 } ?? (lender?.turn == raiseTurn ? lender?.pid : nil)
        raiseTurn += 1
        lender = owner.map { (turn: raiseTurn, pid: $0) }
        shellWindows.forEach { $0.level = level(of: $0, overGame: false) } // 게임 위에 띄운 창이 고른 창을 가리지 않게 한다.
        // macOS는 지금 활성인 앱이 양보해야만 다른 앱을 앞으로 보내 준다.
        NSApp.activate()
        helper?.send(.activate(window.id))
        wake()
        findWine()
        // Command+H로 숨긴 프로그램의 창은 화면 목록에 없어 아래에서 찾지 못하므로 먼저 보이게 한다.
        wine.values.filter(\.isHidden).forEach { $0.unhide() }
        let current = session, turn = raiseTurn, start = Date()
        Task {
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(60))
                // 그 사이 다른 창을 골랐으면 그 창이 앞에 남아야 한다.
                guard session == current, turn == raiseTurn, isOn, !isLocked else { return }
                sync()
                // 전체 화면 게임이 떠 있는 동안에는 짝을 짓지 않으므로 화면을 채운 창을 찾는다.
                let screen = desktop.map { flipped($0.frame) } ?? .null, isGame = fullScreenWindows.contains(window.id)
                if let target = screenWindows().first(where: { isGame ? wine[$0.pid] != nil && $0.frame.contains(screen) : $0.number == links[window.id] }),
                   let app = wine[target.pid] {
                    lender = nil
                    handKeyboard(to: app, number: target.number)
                    return
                }
            }
            // 떴다가 바로 닫힌 창처럼 끝내 찾지 못했으면 키보드를 쓰던 프로그램에 돌려준다. 그 사이 사용자가 다른 것을 눌렀으면 그대로 둔다.
            lender = nil
            let clicked = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) < Date().timeIntervalSince(start)
            guard isOn, NSApp.isActive, switcher == nil, !clicked, let owner, let app = wine[owner],
                  let number = screenWindows().first(where: { $0.pid == owner })?.number else { return }
            handKeyboard(to: app, number: number)
        }
    }

    /// 윈도우 프로그램을 앞으로 보내고 키보드를 넘겨준다. number는 그 프로그램의 맥 창 번호
    private func handKeyboard(to app: NSRunningApplication, number: Int) {
        activate(app)
        // 우리 창은 앱이 활성이 아니어도 키보드를 쥐고 있을 수 있다. 화면에서 뺐다가 그 창 뒤에 다시 놓아 넘겨준다.
        if let key = shellWindows.first(where: \.isKeyWindow) {
            key.orderOut(nil)
            key.order(.below, relativeTo: number)
        }
        sync()
    }

    private func activate(_ app: NSRunningApplication, all: Bool = false) {
        if app.isHidden { app.unhide() }
        #if DEBUG
        if SelfTest.isInvisible { return SelfTest.raise(app, all: all) }
        #endif
        NSApp.yieldActivation(to: app)
        app.activate(from: .current, options: all ? [.activateAllWindows] : [])
    }

    private func findWine() {
        // 켜진 앱의 목록을 읽는 것이 쉬고 있을 때 가장 큰 일이라, 켜지거나 꺼진 앱이 있을 때만 읽는다. 한 번 알아본 앱은 다시 보지 않는다.
        let engine = runner?.engine.id
        if appsWatch == nil {
            appsWatch = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
                if Thread.isMainThread { MainActor.assumeIsolated { self?.appsChanged = true } } else { Task { @MainActor in self?.appsChanged = true } }
            }
        }
        if knownEngine != engine { (knownEngine, knownApps) = (engine, [:]) } else if !appsChanged { return }
        appsChanged = false
        var known: [pid_t: Bool] = [:], found: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            // 막 켜지는 중이라 경로를 아직 모르는 앱은 다음에 다시 본다.
            guard let isWine = knownApps[pid] ?? (app.executableURL == nil ? nil : isWine(app)) else { appsChanged = true; continue }
            known[pid] = isWine
            if isWine { found[pid] = app }
        }
        (knownApps, wine) = (known, found)
    }

    @ObservationIgnored private var knownApps: [pid_t: Bool] = [:]
    @ObservationIgnored private var knownEngine: Engine.ID?
    @ObservationIgnored private var appsWatch: NSKeyValueObservation?
    @ObservationIgnored private var appsChanged = true

    private func isWine(_ app: NSRunningApplication) -> Bool {
        guard let engine = runner?.engine.directory.resolvingSymlinksInPath().path,
              let path = app.executableURL?.resolvingSymlinksInPath().path else { return false }
        return path.hasPrefix(engine + "/")
    }

    /// 겹친 순서를 적어 둔다. 데스크탑이 넘어가는 도중처럼 있어야 할 창이 잠깐 안 보이면 적지 않는다.
    private func rememberOrder(_ list: [ScreenWindow]) {
        guard isOn, !isLocked, !isRestoring, receivedWindows else { return } // 도우미가 창을 알려 주기 전에는 아는 창이 없다.
        var ids: [Int: TaskWindow.ID] = [:]
        for (id, number) in links { ids[number] = .wine(id) }
        for window in shellWindows where !window.isMinimizedInMode { ids[window.windowNumber] = TaskWindow.shell(window).id }
        // 전체 화면 게임이 떠 있는 동안에는 짝을 짓지 않으므로 화면을 채운 창끼리 잇는다.
        let games = fullScreenWindows, screen = desktop.map { flipped($0.frame) } ?? .null
        let covering = games.isEmpty ? [] : list.filter { wine[$0.pid] != nil && $0.frame.contains(screen) }.map(\.number)
        let seen = WindowOrder.match(list.map(\.number), known: ids, games: games.map(TaskWindow.ID.wine), covering: covering)
        let game = seen.first { entry in games.contains { .wine($0) == entry.id } }?.id
        let shown = Set(seen.map(\.id))
        let isMissing = stack.contains { entry in
            if shown.contains(entry.id) { return false }
            switch entry.id {
            case .wine(let id): return windows.contains { $0.id == id && !$0.isMinimized }
            case .shell(let id): return shellWindows.contains { $0.id == id && !$0.isMinimizedInMode }
            }
        }
        if isMissing {
            guard !seen.isEmpty else { return }
            let since = missingSince ?? Date()
            missingSince = since
            guard Date().timeIntervalSince(since) > 1 else { return }
        }
        missingSince = nil
        stack = seen
        if let key = shellWindows.first(where: \.isKeyWindow) { resume = TaskWindow.shell(key).id }
        else if let game { resume = game }
        else { resume = focused ?? lastFocused }
    }

    /// 숨겼던 윈도우 창을 다시 보이고, 창을 쓰던 순서로 되돌린 뒤 쓰던 창에 입력을 돌려준다.
    private func raiseWine() {
        raiseTurn += 1
        restoreTurn += 1
        isRestoring = true
        let turn = raiseTurn, mine = restoreTurn, current = session, wanted = stack, target = resume
        findWine()
        wine.values.forEach { $0.unhide() }
        Task {
            defer { if session == current, restoreTurn == mine { isRestoring = isLocked } }
            // 그 사이 사용자가 다른 창이나 메뉴를 열었으면 초점을 빼앗지 않고 그만둔다.
            @MainActor func isMine() -> Bool { session == current && turn == raiseTurn && isOn && !isLocked }
            try? await Task.sleep(for: .milliseconds(200)) // 숨겼던 창이 다시 나타날 때까지
            guard await reorder(wanted, while: isMine) else { return }
            await focus(target, in: wanted, while: isMine)
            guard isMine() else { return }
            sync()
            // 늦게 다시 나타난 창이 앞을 가렸으면 한 번 더 맞춘다.
            try? await Task.sleep(for: .milliseconds(500))
            guard isMine(), WindowOrder.nextToRaise(wanted: wanted.map(\.number), current: screenWindows().map(\.number)) != nil,
                  await reorder(wanted, while: isMine) else { return }
            await focus(target, in: wanted, while: isMine)
            if isMine() { sync() }
        }
    }

    /// 다른 프로그램의 창은 맨 앞으로 부르는 것밖에 할 수 없으므로, 뒤에 있어야 할 창부터 차례로 부른다.
    private func reorder(_ wanted: [(id: TaskWindow.ID, number: Int)], while isMine: @MainActor () -> Bool) async -> Bool {
        var tried: [Int: Int] = [:]
        for _ in 0..<(wanted.count * 2 + 1) {
            guard isMine() else { return false }
            let list = screenWindows(), order = list.map(\.number)
            placeShells(wanted, order)
            let present = wanted.filter { entry in
                if case .wine = entry.id { order.contains(entry.number) && tried[entry.number, default: 0] < 2 } else { false }
            }
            guard let number = WindowOrder.nextToRaise(wanted: present.map(\.number), current: order),
                  let i = present.firstIndex(where: { $0.number == number }), case .wine(let id) = present[i].id,
                  let app = list.first(where: { $0.number == number }).flatMap({ wine[$0.pid] }) else { break }
            tried[number, default: 0] += 1
            // 이어진 창이 그 프로그램의 창 전부이고 저희끼리 순서가 맞으면 한꺼번에 부른다. 아니면 하나씩 골라 부른다.
            let siblings = present.map(\.number).filter { n in list.contains { $0.number == n && $0.pid == app.processIdentifier } }
            let run = present[max(0, i + 1 - siblings.count)...i].map(\.number)
            let isWhole = run == siblings && WindowOrder.nextToRaise(wanted: siblings, current: order) == nil
            if !isWhole {
                guard await askHelper(toRaise: id, while: isMine) else { return false }
            }
            NSApp.activate()
            activate(app, all: isWhole)
            try? await Task.sleep(for: .milliseconds(100))
        }
        placeShells(wanted, screenWindows().map(\.number))
        return isMine()
    }

    /// 같은 프로그램의 창 가운데 이 창이 앞에 오게 한다. 들어온 직후라면 도우미가 켜질 때까지 기다린다.
    private func askHelper(toRaise id: BottleWindow.ID, while isMine: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<60 where helper == nil || !receivedWindows {
            try? await Task.sleep(for: .milliseconds(50))
            guard isMine() else { return false }
        }
        helper?.send(.activate(id))
        try? await Task.sleep(for: .milliseconds(80))
        return isMine()
    }

    /// 이 앱의 창은 다른 프로그램의 창 바로 위나 아래에 놓을 수 있어 부르지 않고 제자리에 넣는다.
    private func placeShells(_ wanted: [(id: TaskWindow.ID, number: Int)], _ order: [Int]) {
        let present = wanted.filter { order.contains($0.number) }
        guard WindowOrder.nextToRaise(wanted: present.map(\.number), current: order) != nil else { return }
        for (i, entry) in present.enumerated().reversed() {
            guard let window = shellWindows.first(where: { TaskWindow.shell($0).id == entry.id }) else { continue }
            if i + 1 < present.count { window.order(.above, relativeTo: present[i + 1].number) }
            else if let last = present.last(where: { if case .wine = $0.id { true } else { false } }) { window.order(.below, relativeTo: last.number) }
        }
    }

    private func focus(_ target: TaskWindow.ID?, in wanted: [(id: TaskWindow.ID, number: Int)], while isMine: @MainActor () -> Bool) async {
        let list = screenWindows(), present = wanted.filter { entry in list.contains { $0.number == entry.number } }
        switch present.first(where: { $0.id == target }) ?? present.first {
        case (.shell(let id), _)?:
            NSApp.activate()
            shellWindows.first { $0.id == id }?.makeKeyAndOrderFront(nil)
        case (.wine(let id), let number)?:
            guard let pid = list.first(where: { $0.number == number })?.pid, let app = wine[pid] else { return }
            if list.first(where: { window in window.pid == pid && present.contains { $0.number == window.number } })?.number != number {
                guard await askHelper(toRaise: id, while: isMine) else { return }
            }
            NSApp.activate()
            activate(app)
            // 우리 창은 앱이 활성이 아니어도 키보드를 쥐고 있을 수 있다. 화면에서 뺐다가 다시 놓아 넘겨준다.
            if let key = shellWindows.first(where: \.isKeyWindow) {
                key.orderOut(nil)
                key.order(.below, relativeTo: number)
            }
        case nil:
            // 적어 둔 것이 없으면 맨 앞에 나온 윈도우 프로그램을 쓴다.
            NSApp.activate()
            let layers = NSWindow.Level.modeWindow.rawValue..<NSWindow.Level.modeBar.rawValue
            if let app = list.first(where: { layers.contains($0.layer) && wine[$0.pid] != nil }).flatMap({ wine[$0.pid] }) { activate(app, all: true) }
        }
        try? await Task.sleep(for: .milliseconds(60))
        if isMine() { placeShells(wanted, screenWindows().map(\.number)) }
    }

    // MARK: 도우미

    private func startHelper() {
        guard let runner, let taskbar else { return }
        let height = Int(taskbar.frame.height), current = session
        Task {
            do {
                // 맥에 나가 있는 동안이나 앱이 꺼진 동안 엔진이 죽었으면 멈춘 프로그램부터 치운다.
                let cleared = await Task.detached { runner.clearDeadEngine() }.value
                if cleared || diedAway == runner.bottle.id {
                    diedAway = nil
                    forgetPrograms()
                    if session == current, isOn { show("윈도우 엔진이 갑자기 꺼져, 열려 있던 프로그램이 모두 닫혔습니다.", seconds: 12) }
                }
                let helper = try await Task.detached {
                    try runner.startHelper { message in
                        Task { @MainActor in self.handle(message, session: current) }
                    } onExit: {
                        Task { @MainActor in self.helperEnded(session: current) }
                    }
                }.value
                guard session == current, isOn else { return helper.stop() }
                helperStarted = Date()
                self.helper = helper
                watchServer(runner, helper)
                askedIcons = Set(icons.keys)
                helper.send(.taskbar(height))
                knownTray.forEach { helper.send(.adopt($0)) }
                filesChanged() // 아이콘을 다시 요청하게 한다.
                if await Task.detached(operation: { runner.isEngineOutdated }).value {
                    show("엔진이 새 버전으로 바뀌었습니다. 쓰던 것을 저장하고 시작 메뉴의 전원에서 종료한 뒤 다시 켜면 적용됩니다.", seconds: 12)
                }
                try await Task.detached { try runner.applyWindowsLook() }.value
            } catch {
                guard session == current, isOn else { return }
                show(error.localizedDescription)
                // 보틀이 늦게 켜져 도우미를 시작하지 못했으면 다시 해 본다.
                if helper == nil {
                    helperStarted = Date()
                    helperEnded(session: current)
                }
            }
        }
    }

    @ObservationIgnored private var serverWatch: (any DispatchSourceProcess)?
    /// 최근에 엔진이 죽은 때. 망가진 엔진을 끝없이 다시 켜지 않게 한다.
    @ObservationIgnored private var engineDeaths: [Date] = []
    /// 맥에 나가 있는 동안 엔진이 죽은 보틀. 돌아오면 알린다.
    @ObservationIgnored private var diedAway: String?

    /// Wine의 중심인 wineserver가 죽으면 도우미도 프로그램도 끝나지 않고 멈춘 채 남아, 창 목록이 그대로여서 멀쩡해 보인다.
    /// 되살릴 방법이 없으므로 남은 것을 치우고 다시 켠다. 스스로 끝난 것이면 도우미도 곧 끝나므로 조금 기다려 본다.
    private func watchServer(_ runner: WineRunner, _ helper: BottleHelper) {
        serverWatch?.cancel()
        serverWatch = nil
        Task {
            let watch = await Task.detached {
                runner.watchServer {
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1))
                        if self.helper === helper { self.engineDied() } else if !self.isOn { self.engineDiedAway(runner) }
                    }
                }
            }.value
            if self.helper === helper || !isOn { serverWatch = watch } else { watch?.cancel() }
        }
    }

    private func engineDied() {
        engineDeaths = engineDeaths.filter { Date().timeIntervalSince($0) < 300 } + [Date()]
        let isBroken = engineDeaths.count >= 3
        restartWindows(because: "윈도우 엔진이 갑자기 꺼져, 열려 있던 프로그램이 모두 닫혔습니다. "
            + (isBroken ? "자꾸 꺼져서 다시 켜지 않았습니다. 맥으로 돌아갔다 오면 다시 켭니다." : "다시 켜는 중입니다."), reopens: !isBroken)
    }

    /// 멈춘 프로그램은 창도 없이 남아 게임이 켜진 것처럼 보이므로 바로 치운다. 일부러 끈 것이면 곧 모두 끝나므로 조금 기다려 본다.
    private func engineDiedAway(_ runner: WineRunner) {
        Task {
            try? await Task.sleep(for: .seconds(3))
            if await Task.detached(operation: { runner.clearDeadEngine() }).value { diedAway = runner.bottle.id }
        }
    }

    private func handle(_ message: HelperMessage, session: Int) {
        guard session == self.session, isOn else { return }
        switch message {
        case .icon(let request, let icon):
            if let icon { received(icon, request: request) }
            // 아직 설치 중이라 파일이 없었을 수 있으니 다음에 다시 묻는다.
            else if let key = iconRequests.removeValue(forKey: request) { askedIcons.remove(key) }
        case .windows(let new): update(new)
        case .tray(let new): updateTray(new)
        case .trayImage(let id, let icon): if let image = Self.image(icon) { trayImages[id] = image }
        case .hung(let ids): for window in shellWindows { if case .tasks(let model) = window.kind { model.heard(ids) } }
        }
    }

    private func update(_ new: [BottleWindow]) {
        // 남은 시간처럼 제목만 계속 바뀌는 프로그램이 있어도 창을 빠르게 따라가지는 않는다.
        let before = Dictionary(windows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let isTitleOnly = receivedWindows && zOrder == new.map(\.id) && new.allSatisfy { before[$0.id]?.isSame(exceptTitle: $0) == true }
        // 도우미는 앞에 있는 창부터 알려 준다. 작업 표시줄에서는 열린 순서를 지킨다.
        zOrder = new.map(\.id)
        let known = windows.map(\.id)
        let opened = new.filter { !known.contains($0.id) }
        let first = !receivedWindows
        receivedWindows = true
        let next = WindowOrder.keep(first ? barOrder : known, zOrder).compactMap { id in new.first { $0.id == id } }
        barOrder = next.map(\.id)
        if windows != next { windows = next }
        if !opened.isEmpty { findWine() }
        refreshSwitcher(opened: opened)
        refreshPeek()
        if !isTitleOnly { wake() }
        // 알림이나, 전체 화면 게임을 하는 동안 뒤에서 뜬 창은 하던 것에서 키보드를 빼앗지 않는다.
        let screen = desktop.map { flipped($0.frame) } ?? .null
        if !first, !isLocked, let window = opened.first(where: { !$0.isMinimized && !$0.isQuiet && (!isGaming || $0.frame.contains(screen)) }) {
            if toastIsProgress { works.isEmpty ? hideToast() : showWork() } // 오류를 알리는 글은 다른 창이 떠도 남겨 둔다.
            bring(window)
        }
    }

    private func helperEnded(session: Int) {
        guard session == self.session, isOn, shutdown != .final else { return } // 끄는 중에 도우미를 다시 켜면 Wine이 되살아난다.
        helper = nil
        windows = []
        clearTray()
        links = [:]
        receivedWindows = false // 다시 읽은 창을 새로 열린 창으로 보고 앞으로 가져오지 않게 한다.
        guard !isRestartingWindows else { return } // 다 끝난 뒤 restartWindows가 켠다.
        // 한참 잘 돌다가 끝난 것은 실패로 세지 않는다.
        helperFailures = Date().timeIntervalSince(helperStarted) > 60 ? 1 : helperFailures + 1
        guard helperFailures <= 3 else { return show("창 목록을 읽지 못합니다. 윈도우 모드를 껐다 켜 주세요.") }
        Task {
            try? await Task.sleep(for: .seconds(2))
            guard session == self.session, isOn, helper == nil, shutdown != .final, !isRestartingWindows else { return }
            startHelper()
        }
    }

    // MARK: 화면 맞추기

    /// 다음에 화면을 볼 때까지 쉴 시간. 마우스를 누르거나 창이 바뀌면 wake가 바로 깨우므로, 한동안 조용했으면 더 쉰다.
    private var pause: Int {
        let quiet = Date().timeIntervalSince(fastUntil)
        return isGaming ? 1000 : quiet < 0 ? 16 : quiet < 3 ? 200 : 500
    }

    /// 잠시 동안 화면 주사율에 가깝게 창을 따라간다.
    private func wake() {
        let wasSlow = Date() >= fastUntil
        fastUntil = Date().addingTimeInterval(0.6)
        guard wasSlow, isOn, !isGaming else { return }
        sync()
        if isOn { startLoop() } // 길게 쉬고 있던 것을 깨워 바로 따라가게 한다.
    }

    private func sync() {
        guard isOn, let desktop, let taskbar else { return }
        // 윈도우 창은 우리 바탕화면이 맥을 덮고 있을 때만 보여야 한다. 데스크탑이 바뀐 것을 알림보다 먼저 알 수도 있다.
        guard desktop.isOnActiveSpace else { return leave(activating: NSWorkspace.shared.frontmostApplication, parking: true) }
        let date = Date()
        if date.timeIntervalSince(lastSlowWork) >= 1 {
            lastSlowWork = date
            findWine()
            saveShell()
            openLinks()
            if !isGaming {
                if Calendar.current.component(.minute, from: date) != Calendar.current.component(.minute, from: now) { now = date }
                status.refresh()
            }
        }
        let list = screenWindows()
        // 화면을 다 채운 윈도우 창(게임)이 있으면 막대를 치워 게임이 화면 전체를 쓰게 한다.
        let screen = flipped(desktop.frame)
        let game = !isLocked && list.contains { wine[$0.pid] != nil && $0.frame.contains(screen) }
        if game != isGaming {
            isGaming = game
            for panel in covers + [taskbar] {
                if game { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
            }
            if game {
                closeFlyout()
                closePeek()
                titleBars.removeAll()
            } else {
                shellWindows.forEach { $0.level = level(of: $0, overGame: false) }
            }
            setInput(on: !game)
        }
        if game { return rememberOrder(list) }

        // Wine 창과 맥 창 짝짓기. 둘 다 앞에서 뒤 순서라, 위치와 크기가 같은 창이 여럿이어도 순서로 맞는다.
        let live = Set(list.map(\.number)), settled = date >= fastUntil
        // 돌아온 직후에는 아직 나타나지 않은 창의 짝도 남겨 둔다. 곧 전체 화면 게임이 뜨면 다시 짝지을 수 없다.
        if !isRestoring { links = links.filter { live.contains($0.value) } }
        let layers = NSWindow.Level.modeWindow.rawValue..<NSWindow.Level.modeBar.rawValue
        var free = list.filter { wine[$0.pid] != nil && layers.contains($0.layer) }
        var shown: [(window: BottleWindow, screen: ScreenWindow)] = []
        for window in zOrder.compactMap({ id in windows.first { $0.id == id } }) where !window.isMinimized {
            func distance(_ s: ScreenWindow) -> CGFloat {
                abs(s.frame.minX - window.frame.minX) + abs(s.frame.minY - window.frame.minY)
                    + abs(s.frame.width - window.frame.width) + abs(s.frame.height - window.frame.height)
            }
            var match = links[window.id].flatMap { number in free.first { $0.number == number } }
            if let linked = match, settled, distance(linked) > 60 { match = nil }
            if match == nil {
                let taken = Set(links.filter { $0.key != window.id }.values)
                let best = free.filter { !taken.contains($0.number) }.map { ($0, distance($0)) }.min { $0.1 < $1.1 }
                match = best.flatMap { $0.1 < 60 ? $0.0 : nil }
            }
            guard let match else { continue }
            links[window.id] = match.number
            free.removeAll { $0.number == match.number }
            shown.append((window, match))
        }

        var front: TaskWindow.ID?
        if let shell = shellWindows.first(where: \.isKeyWindow) {
            front = TaskWindow.shell(shell).id
        } else if !NSApp.isActive, let app = NSWorkspace.shared.frontmostApplication, wine[app.processIdentifier] != nil {
            front = shown.min { list.firstIndex { [n = $0.screen.number] in $0.number == n }! < list.firstIndex { [n = $1.screen.number] in $0.number == n }! }
                .map { .wine($0.window.id) }
        }
        if focused != front { focused = front }
        if let front { lastFocused = front }
        rememberOrder(list)
        let order = list.filter { layers.contains($0.layer) }.map(\.number)
        if settings.titleBars {
            if case .wine(let id) = front { titleBars.update(shown, order: order, focused: id) }
            else { titleBars.update(shown, order: order, focused: nil) }
        } else { titleBars.removeAll() }
    }

    @ObservationIgnored private var raiseTurn = 0
    @ObservationIgnored private var lastFocused: TaskWindow.ID?

    /// 앞에서 뒤 순서. 창 제목은 읽지 않으므로 화면 기록 권한이 필요 없다.
    private func screenWindows() -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard let number = info[kCGWindowNumber as String] as? Int,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return ScreenWindow(number: number, pid: pid, layer: layer, frame: frame)
        }
    }

    /// AppKit은 왼쪽 아래, 창 목록은 왼쪽 위가 원점이다. 두 번 부르면 원래대로 돌아온다.
    func flipped(_ rect: CGRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.maxY ?? rect.maxY
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// 위쪽 덮개와 작업 표시줄을 뺀, 창을 놓을 수 있는 곳
    private func workArea(in full: NSRect) -> NSRect {
        let top = covers.first?.frame.height ?? 0, bottom = taskbar?.frame.height ?? 0
        let left = covers.dropFirst().filter { $0.frame.minX == full.minX }.map(\.frame.width).first ?? 0
        let right = covers.dropFirst().filter { $0.frame.minX != full.minX }.map(\.frame.width).first ?? 0
        return NSRect(x: full.minX + left, y: full.minY + bottom, width: full.width - left - right, height: full.height - top - bottom)
    }

    private func buildPanels(on screen: NSScreen) {
        receivedWindows = false
        let full = screen.frame, usable = screen.visibleFrame
        screens = NSScreen.screens.map(\.frame)
        let height = max(Self.taskbarHeight, usable.minY - full.minY)
        let top = max(full.maxY - usable.maxY, screen.safeAreaInsets.top, 24)

        let desktop = ModePanel(frame: full, level: .modeDesktop, content: DesktopView(topInset: top, bottomInset: height).environment(self))
        desktop.appearance = NSAppearance(named: .aqua)
        desktop.onMouseDown = { [weak self] _ in
            self?.clickClosedFlyout = self?.flyout != nil
            self?.closeFlyout()
            self?.wake()
        }
        desktop.orderFrontRegardless()
        self.desktop = desktop

        sidePanels = NSScreen.screens.dropFirst().map { screen in
            let panel = ModePanel(frame: screen.frame, level: .modeDesktop, content: Wallpaper().environment(self))
            panel.onMouseDown = { [weak self] event in
                self?.clickClosedFlyout = self?.flyout != nil
                self?.closeFlyout()
                if event.type == .leftMouseDown { self?.desktopClicked() }
            }
            panel.orderFrontRegardless()
            return panel
        }

        var edges = [NSRect(x: full.minX, y: full.maxY - top, width: full.width, height: top)]
        if usable.minX > full.minX { // Dock이 왼쪽
            edges.append(NSRect(x: full.minX, y: full.minY, width: usable.minX - full.minX, height: full.height))
        }
        if usable.maxX < full.maxX { // Dock이 오른쪽
            edges.append(NSRect(x: usable.maxX, y: full.minY, width: full.maxX - usable.maxX, height: full.height))
        }
        covers = edges.map { edge in
            let offset = CGSize(width: full.minX - edge.minX, height: edge.maxY - full.maxY)
            let wallpaper = Wallpaper().environment(self).frame(width: full.width, height: full.height).offset(offset)
                .frame(width: edge.width, height: edge.height, alignment: .topLeading).clipped()
            let panel = ModePanel(frame: edge, level: .modeBar, content: wallpaper)
            panel.orderFrontRegardless()
            return panel
        }

        let bar = NSRect(x: full.minX, y: full.minY, width: full.width, height: height)
        let taskbar = ModePanel(frame: bar, level: .modeBar, content: TaskbarView().environment(self))
        taskbar.onMouseDown = { [weak self] _ in self?.closePeek() }
        taskbar.orderFrontRegardless()
        self.taskbar = taskbar

        for kind in Flyout.allCases {
            let size: NSSize = switch kind {
            case .start: NSSize(width: 640, height: min(720, full.height - height - top - 24))
            case .quick: NSSize(width: 360, height: 300)
            case .calendar: NSSize(width: 334, height: 400)
            case .tray: TrayView.size(count: tray.count)
            }
            let x = kind == .start ? (settings.centered ? full.midX - size.width / 2 : full.minX + 12) : full.maxX - size.width - 12
            let frame = NSRect(x: x, y: bar.maxY + 12, width: size.width, height: size.height)
            let content = switch kind {
            case .start: AnyView(StartMenuView().environment(self))
            case .quick: AnyView(QuickSettingsView().environment(self))
            case .calendar: AnyView(CalendarView().environment(self))
            case .tray: AnyView(TrayView().environment(self))
            }
            let panel = ModePanel(frame: frame, level: .modeFlyout, takesKeys: true, content: content)
            panel.hasShadow = true
            panel.onResignKey = { [weak self] in if self?.flyout == kind { self?.closeFlyout() } }
            panel.onKeyDown = { [weak self] event in
                guard event.keyCode == UInt16(kVK_Escape) else { return false }
                self?.closeFlyout()
                return true
            }
            flyouts[kind] = panel
        }

        let lock = ModePanel(frame: full, level: .modeLock, takesKeys: true, content: LockView().environment(self))
        lock.onKeyDown = { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) { self?.leave() } else { self?.unlock() }
            return true
        }
        lock.onMouseDown = { [weak self] _ in self?.unlock() }
        lock.onScroll = { [weak self] event in self?.scrollLock(event) }
        self.lock = lock
    }

    private var panels: [ModePanel] { [desktop, taskbar, lock].compactMap { $0 } + covers + sidePanels + Array(flyouts.values) }

    private func closePanels() {
        closeSwitcher()
        closePeek()
        hint(nil)
        panels.forEach { $0.close() }
        titleBars.removeAll()
        desktop = nil
        taskbar = nil
        lock = nil
        flyouts = [:]
        covers = []
        sidePanels = []
    }

    // MARK: 입력

    /// 바탕화면 단축키와 마우스 감시. 게임이 전체 화면이면 꺼서 게임의 키와 성능을 건드리지 않는다.
    private func setInput(on: Bool) {
        #if DEBUG
        if SelfTest.isInvisible { return }
        #endif
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        hotKeys.forEach { $0.remove() }
        hotKeys = []
        guard on else { return }
        let mouse: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown]
        if let outside = NSEvent.addGlobalMonitorForEvents(matching: mouse, handler: { [weak self] event in
            let down = event.type == .leftMouseDown || event.type == .rightMouseDown
            MainActor.assumeIsolated {
                if down { self?.closeFlyout() }
                self?.wake()
            }
        }) { monitors.append(outside) }
        if let inside = NSEvent.addLocalMonitorForEvents(matching: mouse, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.wake() }
            return event
        }) { monitors.append(inside) }

        let snapKeys = controlKey | optionKey
        let keys: [(Int, Int, () -> Void)] = [
            (kVK_Escape, controlKey, { [weak self] in self?.toggle(.start) }),
            (kVK_Tab, optionKey, { [weak self] in self?.switchWindow(by: 1) }),
            (kVK_Tab, optionKey | shiftKey, { [weak self] in self?.switchWindow(by: -1) }),
            (kVK_ANSI_D, controlKey | optionKey, { [weak self] in self?.showDesktop() }),
            (kVK_ANSI_E, controlKey | optionKey, { [weak self] in self?.openExplorer() }),
            (kVK_ANSI_R, controlKey | optionKey, { [weak self] in self?.openShell(.run) }),
            (kVK_ANSI_L, controlKey | optionKey, { [weak self] in self?.showLock() }),
            (kVK_LeftArrow, snapKeys, { [weak self] in self?.snapFocused(.left) }),
            (kVK_RightArrow, snapKeys, { [weak self] in self?.snapFocused(.right) }),
            (kVK_UpArrow, snapKeys, { [weak self] in self?.snapFocused(.full) }),
            (kVK_DownArrow, snapKeys, { [weak self] in
                guard let self, let window = taskWindows.first(where: { $0.id == self.focused }) else { return }
                switch window {
                case .wine(let w) where w.isMaximized: helper?.send(.restore(w.id))
                case .shell(let w) where w.isMaximizedInMode: w.toggleMaximize()
                default: minimize(window)
                }
            }),
        ]
        hotKeys = keys.compactMap { key, modifiers, action in
            HotKey(key, modifiers) { [weak self] in if self?.isLocked == false { action() } }
        }
    }

    /// Command+Tab을 윈도우 창 전환으로 쓴다. 윈도우의 Alt+Tab처럼 전체 화면 게임 중에도 된다.
    private func takeCommandTab() {
        #if DEBUG
        if SelfTest.isInvisible { return }
        #endif
        guard CommandTab.takeOver() else { return }
        tabKeys = [(cmdKey, 1), (cmdKey | shiftKey, -1)].compactMap { modifiers, step in
            HotKey(kVK_Tab, modifiers) { [weak self] in
                if self?.isLocked == false { self?.switchWindow(by: step, holding: .maskCommand) }
            }
        }
        if tabKeys.count < 2 { CommandTab.giveBack() }
    }

    /// 게임이나 이 앱이 멈춰 있어도 받도록, 단축키는 따로 도는 지킴이(TaskKeeper)가 받는다.
    private func takeTaskKey() {
        if keeperLink == nil {
            keeperLink = TaskKeeperLink { [weak self] in self?.openTasks() } noKey: { [weak self] in self?.warnTaskKey() } failed: { [weak self] in self?.takeTaskKeyHere() }
        }
        if let runner { keeperLink?.start(bottle: runner.bottle.id) }
    }

    /// 지킴이를 띄울 수 없을 때만 앱이 직접 받는다. 이때는 앱까지 멈추면 열리지 않는다.
    private func takeTaskKeyHere() {
        #if DEBUG
        if SelfTest.isInvisible { return print("no keeper") }
        #endif
        guard isOn, taskKey == nil else { return }
        taskKey = HotKey(kVK_Escape, cmdKey | shiftKey) { [weak self] in self?.openTasks() }
        if taskKey == nil { warnTaskKey() }
    }

    private func warnTaskKey() {
        show("다른 앱이 Command+Shift+Esc를 쓰고 있어 작업 관리자를 단축키로 열 수 없습니다. 작업 표시줄의 오른쪽 메뉴에서 여세요.", seconds: 10)
    }

    #if DEBUG
    var stackTitles: String {
        "\(frontToBack().map { ($0.isMinimized ? "_" : "") + $0.title }) \(taskWindows.map(\.title)) \(taskWindows.first { $0.id == resume }?.title ?? "-")"
    }
    func fireCommandTab() { tabKeys.first.map { HotKey.fire($0.id) } }
    #endif

    private var fullScreenWindows: [BottleWindow.ID] {
        guard isGaming, let desktop else { return [] }
        let screen = flipped(desktop.frame)
        return windows.filter { !$0.isMinimized && $0.frame.contains(screen) }.map(\.id)
    }

    /// 누르고 있던 Option이나 Command를 떼면 고른 창으로 간다.
    @ObservationIgnored private var switcherKey = CGEventFlags.maskAlternate
    private var isSwitcherHeld: Bool {
        #if DEBUG
        if SelfTest.holdSwitcher { return true }
        #endif
        return CGEventSource.flagsState(.combinedSessionState).contains(switcherKey)
    }

    /// 화면에서 앞에 있는 창부터. 최소화한 창은 맨 뒤다.
    private func frontToBack() -> [TaskWindow] {
        let order = screenWindows().map(\.number), games = fullScreenWindows
        func depth(_ w: TaskWindow) -> Int {
            switch w {
            case .wine(let w) where games.contains(w.id): -1
            case .wine(let w): links[w.id].flatMap(order.firstIndex) ?? .max
            case .shell(let w): order.firstIndex(of: w.windowNumber) ?? .max
            }
        }
        return taskWindows.map { ($0, depth($0)) }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// 미리보기 카드의 너비를 정하는 창 모양. 최소화한 Wine 창은 크기를 알 수 없어 지난번 그림을 따른다.
    private func aspect(_ window: TaskWindow) -> CGFloat {
        let size = switch window {
        case .wine(let w) where w.isMinimized: previews[window.id]?.size ?? CGSize(width: 16, height: 10)
        case .wine(let w): w.frame.size
        case .shell(let w): CGSize(width: w.frame.width, height: w.frame.height - Previews.titleBar)
        }
        return size.width / max(size.height, 1)
    }

    func switchWindow(by step: Int, holding key: CGEventFlags = .maskAlternate) {
        switcherKey = key
        if let current = switcher {
            switcher?.index = (current.index + step + current.items.count) % current.items.count
            return
        }
        let items = frontToBack(), games = fullScreenWindows
        guard !items.isEmpty, let desktop else { return }
        closeFlyout()
        closePeek()
        previews = previews.filter { id, _ in items.contains { $0.id == id } }
        for case .shell(let window) in items where !window.isMinimizedInMode { previews[.shell(window.id)] = Previews.capture(window) }
        let source = runner.map { Previews(bottle: $0.bottle) }
        source?.ask()
        closing = []
        let (layout, frame) = switcherPlace(items, on: desktop.frame)
        switcher = (items, items.count > 1 && (focused != nil || !games.isEmpty) ? (step + items.count) % items.count : 0, layout)
        let panel = ModePanel(frame: frame, level: .modeSwitcher, content: SwitcherView().environment(self))
        panel.hasShadow = true
        // 완전히 투명하면 누른 것이 아래 창으로 새므로 거의 보이지 않는 색을 칠한다.
        switcherPanels = NSScreen.screens.map { screen in
            let blank = ModePanel(frame: screen.frame, level: .modeSwitcher, content: Color.black.opacity(0.01))
            blank.onMouseDown = { [weak self] _ in self?.closeSwitcher() }
            return blank
        } + [panel]
        switcherPanels.forEach { $0.orderFrontRegardless() }
        takeEscape()
        switcherTurn += 1
        let current = session, turn = switcherTurn
        Task {
            while isSwitcherHeld, session == current, isOn {
                try? await Task.sleep(for: .milliseconds(30))
                if switcherTurn == turn, switcher != nil { source?.take().forEach { previews[.wine($0)] = $1 } }
            }
            // 취소한 뒤 키를 떼지 않고 다시 Tab을 눌렀으면 새로 연 화면이 이어받는다.
            guard switcherTurn == turn else { return }
            source?.clear()
            returnEscape()
            if session == current, isOn { finishSwitcher() }
        }
    }

    private func switcherPlace(_ items: [TaskWindow], on screen: NSRect) -> (SwitcherLayout, NSRect) {
        let layout = SwitcherLayout(aspects: items.map(aspect), in: CGSize(width: screen.width * 0.86, height: screen.height * 0.86)), size = layout.size
        return (layout, NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2, width: size.width, height: size.height))
    }

    /// 전환 화면에서 닫으라고 한 창. 같은 창에 두 번 보내지 않는다.
    @ObservationIgnored private var closing = Set<TaskWindow.ID>()

    /// 전환 화면을 둔 채 창 하나를 닫는다. 창의 닫기 단추를 누른 것과 같아서, 저장할지 묻는 프로그램은 바로 닫히지 않는다.
    func closeInSwitcher(at index: Int? = nil) {
        guard let switcher, switcher.items.indices.contains(index ?? switcher.index) else { return }
        let window = switcher.items[index ?? switcher.index]
        guard closing.insert(window.id).inserted else { return }
        switch window {
        case .wine(let w): helper?.send(.close(w.id)) // 앞으로 가져오지 않는다. 전환 화면이 떠 있는 동안에는 하던 창이 그대로 앞에 있어야 한다.
        case .shell(let w): w.close()
        }
    }

    /// 닫힌 창을 전환 화면에서 뺀다. 고른 창이 닫혔으면 그 자리에 온 다음 창을 고른다.
    private func refreshSwitcher(opened: [BottleWindow] = []) {
        guard let old = switcher, let desktop, let panel = switcherPanels.last else { return }
        let live = Set(taskWindows.map(\.id)), items = old.items.filter { live.contains($0.id) }
        guard !items.isEmpty else { return closeSwitcher() }
        var chosen = old.items[old.index].id
        // 닫으려던 창이 저장할지 물으면 그 창을 골라, 키를 떼면 답할 수 있게 한다.
        for case .wine(let w) in items where closing.contains(.wine(w.id)) && opened.contains(where: { $0.isDialog && $0.executable == w.executable }) { chosen = .wine(w.id) }
        let index = items.firstIndex { $0.id == chosen } ?? min(old.items[..<old.index].count { live.contains($0.id) }, items.count - 1)
        guard items.count != old.items.count else {
            if index != old.index { switcher?.index = index }
            return
        }
        let (layout, frame) = switcherPlace(items, on: desktop.frame)
        switcher = (items, index, layout)
        panel.setFrame(frame, display: true)
    }

    /// 창을 바꾸지 않고 전환 화면만 닫는다. 전환 화면은 초점을 가져간 적이 없어 쓰던 창이 그대로 앞에 있다.
    func closeSwitcher() {
        switcher = nil
        let panels = switcherPanels
        switcherPanels = []
        panels.forEach { $0.orderOut(nil) }
        Task { panels.forEach { $0.close() } } // 누른 것을 처리하는 중인 판이 바로 사라지지 않게 한다.
    }

    /// 고른 창으로 간다. 취소했으면 아무것도 하지 않는다.
    func finishSwitcher(at index: Int? = nil) {
        guard let switcher, switcher.items.indices.contains(index ?? switcher.index) else { return }
        let chosen = switcher.items[index ?? switcher.index]
        closeSwitcher()
        guard taskWindows.contains(where: { $0.id == chosen.id }) else { return }
        // 게임 창은 항상 맨 위에 떠 있으므로, 다른 창으로 가려면 윈도우처럼 게임을 최소화한다.
        let games = fullScreenWindows
        if case .wine(let w) = chosen, games.contains(w.id) {} else { games.forEach { helper?.send(.minimize($0)) } }
        bring(chosen)
    }

    /// 전환 화면은 키보드를 받지 않으므로 Esc와 Delete를 단축키로 받는다. 취소한 Esc가 게임이나 맥에 가지 않게 Option이나 Command를 뗄 때까지 쥐고 있는다.
    private func takeEscape() {
        #if DEBUG
        if SelfTest.isInvisible { return }
        #endif
        guard escapeKeys.isEmpty else { return }
        CommandTab.takeEscape()
        escapeKeys = [optionKey, optionKey | shiftKey, cmdKey, cmdKey | shiftKey].flatMap { modifiers in
            [HotKey(kVK_Escape, modifiers) { [weak self] in self?.closeSwitcher() }]
                + [kVK_Delete, kVK_ForwardDelete].map { HotKey($0, modifiers) { [weak self] in self?.closeInSwitcher() } }
        }.compactMap { $0 }
    }

    private func returnEscape() {
        escapeKeys.forEach { $0.remove() }
        escapeKeys = []
        CommandTab.returnEscape()
    }

    private func observe() {
        #if DEBUG
        if SelfTest.isInvisible { return } // 시험하는 동안 사용자가 맥 앱을 써도 초점을 되찾으려 하지 않는다.
        #endif
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append((workspace, workspace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    self?.wake() // 앞에 있는 창이 바뀐 것을 작업 표시줄과 제목 줄에 바로 보인다.
                    guard let self, let app, app.processIdentifier != getpid(), !self.isWine(app),
                          app.activationPolicy == .regular else { return }
                    // 다른 데스크탑으로 넘어가 맥 앱을 고르면 맥으로 돌아간다.
                    // 그 밖에는 맥 앱이 저절로 앞에 나온 것이다. 창은 가려져 있지만 키보드를 가져가므로 되찾는다.
                    if self.desktop?.isOnActiveSpace == false { self.leave(activating: app, parking: true) } else { self.takeBack() }
                }
            }))
        // 맥의 다른 데스크탑이나 전체 화면 앱으로 넘어가면 우리 바탕화면은 따라가지 않는다. 윈도우 창이 거기에 뜨지 않게 바로 맥으로 돌아간다.
        observers.append((workspace, workspace.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isOn, self.desktop?.isOnActiveSpace == false else { return }
                    self.leave(activating: NSWorkspace.shared.frontmostApplication, parking: true)
                }
            }))
        let center = NotificationCenter.default
        observers.append((center, center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.rebuild(force: false) }
            }))
    }

    @ObservationIgnored private var takenBack: [Date] = []

    /// 맥 앱에 빼앗긴 키보드를 쓰던 창으로 되돌린다. 계속 빼앗는 앱과 다투지 않게 10초에 세 번까지만 한다.
    private func takeBack() {
        takenBack = takenBack.filter { $0.timeIntervalSinceNow > -10 } + [Date()]
        guard takenBack.count <= 3 else { return }
        if isLocked {
            NSApp.activate()
            lock?.makeKeyAndOrderFront(nil)
        } else if let top = shellWindows.last(where: \.isOverGame) {
            bring(.shell(top))
        } else if let last = lastFocused, let window = taskWindows.first(where: { $0.id == last && !$0.isMinimized }) {
            bring(window)
        } else {
            NSApp.activate()
        }
    }

    /// 화면 크기나 작업 표시줄 위치가 바뀌면 조각을 다시 만든다.
    func rebuild(force: Bool = true) {
        guard isOn, let screen = NSScreen.screens.first, force || NSScreen.screens.map(\.frame) != screens else { return }
        let received = receivedWindows, old = panels
        flyout = nil
        closeSwitcher()
        closePeek()
        titleBars.removeAll()
        // 새 판으로 덮은 뒤에 옛 판을 치워야 그 사이 맥 화면이 비치지 않는다.
        buildPanels(on: screen)
        receivedWindows = received
        if isLocked { lock?.orderFrontRegardless() }
        if isGaming { (covers + [taskbar].compactMap { $0 }).forEach { $0.orderOut(nil) } }
        old.forEach { $0.close() }
        if shutdown != nil { showShutdownPanel() }
        placeToast()
        if let taskbar { helper?.send(.taskbar(Int(taskbar.frame.height))) }
        // 모니터를 뽑거나 해상도를 바꾸면 화면 밖에 남는 창이 생기므로 안으로 옮긴다.
        let area = workArea(in: screen.frame), inside = flipped(area)
        shellWindows.forEach { $0.refit(to: area) }
        for window in windows where !window.isMinimized && !window.isMaximized {
            let title = CGPoint(x: window.frame.midX, y: window.frame.minY + 10)
            guard !screens.contains(where: { flipped($0).contains(title) }) else { continue }
            helper?.send(.move(window.id, CGPoint(x: max(inside.minX, min(window.frame.minX, inside.maxX - window.frame.width)),
                                                  y: max(inside.minY, min(window.frame.minY, inside.maxY - window.frame.height)))))
        }
        if isLocked { lock?.makeKeyAndOrderFront(nil) } else if !force { raiseWine() }
        sync()
    }

    /// 창과 게임 위에 잠깐 글을 띄운다. progress는 '여는 중'처럼 창이 뜨면 필요 없어지는 글이다.
    func show(_ message: String, seconds: Double = 5, progress: Bool = false) {
        guard isOn, !isLocked, shutdown != .final, desktop?.isOnActiveSpace != false else {
            if !progress { heldToast = (message, max(seconds, 8)) }
            return
        }
        heldToast = nil
        toast = message
        toastIsProgress = progress
        toastTurn += 1
        let turn = toastTurn
        placeToast()
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard toastTurn == turn else { return }
            hideToast()
            showWork()
        }
    }

    private func showHeldToast() {
        if let held = heldToast { show(held.message, seconds: held.seconds) } else { showWork() }
    }

    /// 바탕화면에 그리면 창에 가려지므로 따로 판을 만들어 모든 창 위에 둔다. 누르는 것은 아래의 창으로 지나간다.
    private func placeToast() {
        let old = toastPanel
        toastPanel = nil
        if isOn, let toast, let desktop, let taskbar {
            let panel = ModePanel(frame: NSRect(x: 0, y: 0, width: 10, height: 10), level: .modeSwitcher, content: ToastView(text: toast))
            panel.ignoresMouseEvents = true
            let size = panel.contentView?.fittingSize ?? .zero
            let bottom = isGaming ? desktop.frame.minY : taskbar.frame.maxY
            panel.setFrame(NSRect(x: desktop.frame.maxX - size.width - 16, y: bottom + 16, width: size.width, height: size.height), display: true)
            panel.orderFrontRegardless()
            toastPanel = panel
        }
        old?.close()
    }

    private func hideToast() {
        toast = nil
        placeToast()
    }
}

/// 작업 표시줄에 나오는 창 하나
enum TaskWindow: Identifiable {
    case wine(BottleWindow), shell(ShellWindow)
    enum ID: Hashable { case wine(Int), shell(Int) }

    var id: ID {
        switch self { case .wine(let w): .wine(w.id); case .shell(let w): .shell(w.id) }
    }
    @MainActor var title: String {
        switch self { case .wine(let w): w.title; case .shell(let w): w.kind.title }
    }
    @MainActor var isMinimized: Bool {
        switch self { case .wine(let w): w.isMinimized; case .shell(let w): w.isMinimizedInMode }
    }
    /// 같은 프로그램의 창을 한 단추로 묶는 기준
    @MainActor var app: String {
        switch self { case .wine(let w): w.executable.lowercased(); case .shell(let w): w.kind.name }
    }
}
