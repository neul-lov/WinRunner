import AppKit
import Carbon.HIToolbox
import Core
import Foundation
import Observation

@MainActor @Observable
final class AppModel {
    /// 늘 여는 윈도우의 ID를 적어 두는 이름
    private static let windows = "windowsBottle"

    private let workspace = Workspace.standard()
    private(set) var engines: [Engine] = []
    private(set) var bottles: [Bottle] = []
    var selection: Bottle.ID?
    let windowsMode = WindowsMode()
    private(set) var hotKeyWorks = true
    private(set) var hotKey: HotKey?
    @ObservationIgnored private var swipeMonitor: Any?
    @ObservationIgnored private var desktopSwipe: Swipe?
    @ObservationIgnored private var isWaiting = false
    private(set) var busy: String?
    private(set) var active = false
    private(set) var isolated = false
    private(set) var log = ""
    var errorMessage: String?
    @ObservationIgnored var openManager: () -> Void = {}
    @ObservationIgnored var isManagerVisible: () -> Bool = { false }

    var selected: Bottle? { bottles.first { $0.id == selection } }

    init() { reload() }

    func reload() {
        let newEngines = workspace.listEngines(), newBottles = workspace.listBottles()
        if engines != newEngines { engines = newEngines }
        if bottles != newBottles { bottles = newBottles }
        if selected == nil {
            // 진짜 컴퓨터처럼 늘 같은 윈도우를 연다. 아직 정하지 않았으면 스팀이 있는 것, 마지막에 쓰던 것 순서다.
            let chosen = UserDefaults.standard.string(forKey: Self.windows), last = UserDefaults.standard.string(forKey: "lastBottle")
            let bottle = bottles.first { $0.id == chosen } ?? bottles.first(where: SteamInstall.isInstalled) ?? bottles.first { $0.id == last } ?? bottles.first
            if let bottle { choose(bottle.id) }
        }
    }

    /// 선택한 보틀의 상태를 읽는다. 앱을 다시 켜도 실행 중인 프로그램을 알 수 있다.
    func refresh() async {
        guard let bottle = selected else { return }
        let workspace = workspace
        let state = await Task.detached {
            let active = (try? WineRunner(workspace: workspace, bottle: bottle))?.isActive() ?? false
            let text = workspace.logFiles(for: bottle).first.map { workspace.readLog($0, last: 100_000) }
            return (active, Isolation.outsideLinks(in: bottle.prefix).isEmpty, text ?? "")
        }.value
        guard selection == bottle.id else { return }
        if active != state.0 { active = state.0 }
        if isolated != state.1 { isolated = state.1 }
        if log != state.2 { log = state.2 }
    }

    /// 처음 열었을 때 쓸 윈도우를 만들고 바로 들어간다.
    func createWindows() {
        guard let engine = engines.first else { return show(RunnerError.noEngine) }
        perform("윈도우를 준비하는 중… 1분쯤 걸립니다.") { [workspace] in
            try workspace.createBottle(name: "윈도우", engine: engine).id
        } then: { id in
            self.reload()
            self.choose(id)
            self.busy = nil
            self.enterWindowsMode()
        }
    }

    func choose(_ id: Bottle.ID) {
        selection = id
        UserDefaults.standard.set(id, forKey: Self.windows)
    }

    func setEngine(_ id: Engine.ID, for bottle: Bottle) {
        guard let engine = engines.first(where: { $0.id == id }) else { return }
        perform("엔진을 바꾸는 중…") { [workspace] in try workspace.setEngine(engine, for: bottle) }
    }

    func delete(_ bottle: Bottle) {
        perform("휴지통으로 옮기는 중…") { [workspace] in try workspace.deleteBottle(bottle) }
    }

    func forceStop(_ bottle: Bottle) {
        perform("강제 종료하는 중…") { [workspace] in
            try WineRunner(workspace: workspace, bottle: bottle).forceStop()
        }
    }

    /// 디스코드에 알릴 게임을 찾을 윈도우와 디스코드 애플리케이션 ID. 설정에서 껐거나 ID가 없으면 nil이다.
    func gameSource() -> (WineRunner, app: String, hidden: Set<String>)? {
        let settings = windowsMode.settings, app = settings.discordApp.trimmingCharacters(in: .whitespaces)
        guard settings.discord, app.wholeMatch(of: /[0-9]{17,20}/) != nil, let bottle = selected,
              let runner = try? WineRunner(workspace: workspace, bottle: bottle) else { return nil }
        return (runner, app, settings.discordHidden)
    }

    /// 디스코드에 유튜브 노래를 알릴 때 쓸 것. 설정에서 껐거나 ID나 브라우저 스크립트가 없으면 nil이다.
    func musicSource() -> MusicPresence.Source? {
        #if DEBUG
        if SelfTest.isInvisible { return ProcessInfo.processInfo.environment["WINRUNNER_MUSIC"].map { MusicPresence.Source(app: "100000000000000000", key: $0, videos: false) } }
        #endif
        let settings = windowsMode.settings, app = settings.discordApp.trimmingCharacters(in: .whitespaces)
        guard settings.music, app.wholeMatch(of: /[0-9]{17,20}/) != nil, let key = settings.musicKey else { return nil }
        return MusicPresence.Source(app: app, key: key, videos: settings.musicVideos)
    }

    // MARK: 윈도우 모드

    func registerHotKey() {
        hotKey = HotKey(kVK_ANSI_M, controlKey | optionKey) { [weak self] in
            guard let self else { return }
            if windowsMode.isOn { windowsMode.leave() } else { enterWindowsMode() }
        }
        hotKeyWorks = hotKey != nil
    }

    func enterWindowsMode() {
        guard !windowsMode.isOn else { return }
        // Dock이나 Command+Tab으로 부르면 macOS가 윈도우 바탕화면이 있는 데스크탑으로 넘겨 준다. 먼저 기다려 보고, 아니면 여기에 연다.
        guard windowsMode.isParkedElsewhere else { return enterHere() }
        guard !isWaiting else { return }
        isWaiting = true
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            isWaiting = false
            enterHere()
        }
    }

    /// 앱을 끝내라고 했을 때. 윈도우에서 도는 것이 있으면 끝내지 않고, 윈도우 화면에서 모두 끈 뒤 스스로 끝난다. 저장할지 묻는 창이 거기에만 보이기 때문이다.
    func shutDownIfRunning() -> Bool {
        if windowsMode.shutdown == .final { return isWindowsActive }
        guard isWindowsActive, let bottle = selected, let runner = try? WineRunner(workspace: workspace, bottle: bottle) else { return false }
        if !windowsMode.isOn { windowsMode.enter(runner) }
        windowsMode.shutDownWindows()
        return windowsMode.shutdown != nil
    }

    private var isWindowsActive: Bool {
        guard let bottle = selected else { return false }
        return (try? WineRunner(workspace: workspace, bottle: bottle))?.isActive() ?? false
    }

    private func enterHere() {
        guard !windowsMode.isOn else { return }
        // 새로 연 앱은 바로 윈도우 화면으로 간다. 윈도우 프로그램은 앱과 따로 돌아 그대로 남는다.
        if busy == nil, !windowsMode.isBusy, AppUpdate.restartIfNeeded() { return }
        guard busy == nil, let bottle = selected else {
            openManager()
            if busy == nil, bottles.isEmpty { createWindows() }
            return
        }
        do { windowsMode.enter(try WineRunner(workspace: workspace, bottle: bottle)) } catch { show(error) }
    }

    /// 맥 바탕화면의 빈 곳에서 두 손가락으로 오른쪽으로 쓸면 윈도우 모드로 간다. 마우스 종류의 이벤트라 권한이 필요 없다.
    func watchDesktopSwipe() {
        swipeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.scrolled(event, overDesktop: Self.isPointerOverDesktop) }
        }
    }

    func scrolled(_ event: NSEvent, overDesktop: @autoclosure () -> Bool) {
        guard !windowsMode.isOn, event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) { desktopSwipe = overDesktop() ? Swipe() : nil }
        desktopSwipe?.add(event.fingerX, event.scrollingDeltaY)
        if let swipe = desktopSwipe, swipe.x > 0, swipe.passed(200) {
            desktopSwipe = nil
            enterWindowsMode()
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) { desktopSwipe = nil }
    }

    /// 앱 창은 0 이상의 층에 있고 바탕화면과 그 아이콘은 음수 층에 있다. Dock이나 화면 전체를 덮는 투명한 창(20 이상)은 뺀다.
    static var isPointerOverDesktop: Bool {
        guard let height = NSScreen.screens.first?.frame.height,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return false }
        let mouse = CGPoint(x: NSEvent.mouseLocation.x, y: height - NSEvent.mouseLocation.y)
        return !list.contains { window in
            guard let layer = window[kCGWindowLayer as String] as? Int, (0..<20).contains(layer),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return false }
            return frame.contains(mouse)
        }
    }

    private func perform<T: Sendable>(_ label: String, _ work: @escaping @Sendable () throws -> T,
                                      then finish: @escaping @MainActor (T) -> Void = { _ in }) {
        guard busy == nil else { return }
        busy = label
        Task {
            do { finish(try await Task.detached(operation: work).value) } catch { show(error) }
            reload()
            await refresh()
            busy = nil
        }
    }

    private func show(_ error: Error) {
        errorMessage = error.localizedDescription
        openManager()
    }
}
