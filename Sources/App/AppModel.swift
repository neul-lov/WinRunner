import AppKit
import Carbon.HIToolbox
import Core
import Foundation
import Observation

@MainActor @Observable
final class AppModel {
    nonisolated static let notepad = "notepad.exe"

    private let workspace = Workspace.standard()
    private(set) var engines: [Engine] = []
    private(set) var bottles: [Bottle] = []
    var selection: Bottle.ID?
    let windowsMode = WindowsMode()
    private(set) var hotKeyWorks = true
    private(set) var hotKey: HotKey?
    @ObservationIgnored private var swipeMonitor: Any?
    @ObservationIgnored private var desktopSwipe: Swipe?
    private(set) var busy: String?
    private(set) var active = false
    private(set) var isolated = false
    private(set) var log = ""
    var errorMessage: String?

    var selected: Bottle? { bottles.first { $0.id == selection } }

    init() { reload() }

    func reload() {
        let newEngines = workspace.listEngines(), newBottles = workspace.listBottles()
        if engines != newEngines { engines = newEngines }
        if bottles != newBottles { bottles = newBottles }
        if selected == nil {
            let last = UserDefaults.standard.string(forKey: "lastBottle")
            selection = (bottles.first { $0.id == last } ?? bottles.first)?.id
        }
    }

    /// 선택한 보틀의 상태를 읽는다. 앱을 다시 켜도 실행 중인 프로그램을 알 수 있다.
    func refresh() async {
        guard let bottle = selected else { return }
        let workspace = workspace
        let state = await Task.detached {
            let active = (try? WineRunner(workspace: workspace, bottle: bottle))?.isActive() ?? false
            let text = workspace.logFiles(for: bottle).first.map(workspace.readLog)
            return (active, Isolation.outsideLinks(in: bottle.prefix).isEmpty, text ?? "")
        }.value
        guard selection == bottle.id else { return }
        if active != state.0 { active = state.0 }
        if isolated != state.1 { isolated = state.1 }
        if log != state.2 { log = state.2 }
    }

    func create(name: String) {
        guard let engine = engines.first else { return show(RunnerError.noEngine) }
        perform("보틀을 만드는 중…") { [workspace] in
            try workspace.createBottle(name: name, engine: engine).id
        } then: { self.selection = $0 }
    }

    func setEngine(_ id: Engine.ID, for bottle: Bottle) {
        guard let engine = engines.first(where: { $0.id == id }) else { return }
        perform("엔진을 바꾸는 중…") { [workspace] in try workspace.setEngine(engine, for: bottle) }
    }

    func delete(_ bottle: Bottle) {
        perform("휴지통으로 옮기는 중…") { [workspace] in try workspace.deleteBottle(bottle) }
    }

    func runNotepad(in bottle: Bottle) {
        // 윈도우 창은 윈도우 모드에서만 보인다.
        enterWindowsMode()
        guard windowsMode.isOn, let notepad = BottleProgram.builtIn.first(where: { $0.kind == .notepad }) else { return }
        windowsMode.run(notepad)
    }

    func closeNotepad(in bottle: Bottle) {
        perform("메모장에 종료를 요청하는 중…") { [workspace] in
            try WineRunner(workspace: workspace, bottle: bottle).requestClose(Self.notepad)
        }
    }

    func forceStop(_ bottle: Bottle) {
        perform("강제 종료하는 중…") { [workspace] in
            try WineRunner(workspace: workspace, bottle: bottle).forceStop()
        }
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
        guard busy == nil, let bottle = selected else { return }
        UserDefaults.standard.set(bottle.id, forKey: "lastBottle")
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

    private func show(_ error: Error) { errorMessage = error.localizedDescription }
}
