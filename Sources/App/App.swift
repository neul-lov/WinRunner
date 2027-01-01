import AppKit
import Core
import SwiftUI

@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains(CommandTab.guardArgument) { return CommandTab.runGuard() }
        if let at = CommandLine.arguments.firstIndex(of: TaskKeeperLink.argument) { return MainActor.assumeIsolated { TaskKeeper.run(Array(CommandLine.arguments[at...])) } }
        WinRunnerApp.main()
    }
}

struct WinRunnerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        // 윈도우 관리 창은 AppDelegate가 필요할 때만 연다. 앱을 열면 바로 윈도우 화면으로 가기 때문이다.
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("윈도우로 가기") { delegate.model.enterWindowsMode() }
                    Button("윈도우 관리…") { delegate.showManager() }.keyboardShortcut(",")
                }
                // 윈도우 화면에서 Command+Q를 누르면 앱 전체가 아니라 쓰던 창만 닫는다.
                CommandGroup(replacing: .appTermination) {
                    Button("WinRunner 종료") { delegate.quitOrClose() }.keyboardShortcut("q")
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = AppModel()
    private var manager: NSWindow?
    private var statusItem: NSStatusItem?

    // 주소로 열리면 didFinish보다 먼저 윈도우 모드에 들어가므로 되돌리기는 여기서 한다.
    func applicationWillFinishLaunching(_ notification: Notification) {
        AppUpdate.remember()
        #if DEBUG
        SelfTest.hideIfAsked()
        if !SelfTest.isInvisible { CommandTab.restoreIfNeeded() }
        #else
        CommandTab.restoreIfNeeded()
        #endif
        ModeSignal.publish(windowsMode: false)
        model.openManager = { [weak self] in self?.showManager() }
        model.windowsMode.openManager = { [weak self] in self?.showManager() }
        model.windowsMode.reenter = { [weak self] in self?.model.enterWindowsMode() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if SelfTest.isInvisible {
            // 가짜 디스코드를 주었을 때만 켠다. 사용자의 디스코드 프로필은 건드리지 않는다.
            if ProcessInfo.processInfo.environment["WINRUNNER_DISCORD"] != nil { GamePresence.start(model) }
            model.enterWindowsMode()
            return SelfTest.startIfAsked(model)
        }
        #endif
        model.registerHotKey()
        model.watchDesktopSwipe()
        makeStatusItem()
        GamePresence.start(model)
        model.enterWindowsMode()
        #if DEBUG
        SelfTest.startIfAsked(model)
        #endif
    }

    /// 맥 바탕화면의 '윈도우' 아이콘이 winrunner://windows를 연다.
    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.scheme == "winrunner" && $0.host() == "windows" }) { model.enterWindowsMode() }
    }

    /// Dock의 아이콘을 누르거나 앱을 다시 열면 하던 윈도우 화면으로 돌아간다.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model.enterWindowsMode()
        return false
    }

    /// 맥으로 돌아가면 이 앱을 숨겨 두므로, Command+Tab으로 고르면 여기로 온다.
    func applicationDidUnhide(_ notification: Notification) {
        if manager?.isVisible != true { model.enterWindowsMode() }
    }

    /// Command+H나 다른 앱의 '나머지 숨기기'로 바탕화면이 사라지면 윈도우 창만 맥 위에 남는다. 그럴 때는 맥으로 돌아간다.
    func applicationDidHide(_ notification: Notification) {
        if NSApp.isHidden, model.windowsMode.isOn { model.windowsMode.leave() }
    }

    /// 관리 창을 닫으면 앱을 숨긴다. 그래야 Command+Tab으로 다시 고른 것을 알 수 있다.
    func windowWillClose(_ notification: Notification) {
        if !model.windowsMode.isOn { DispatchQueue.main.async { NSApp.hide(nil) } }
    }

    func quitOrClose() {
        guard model.windowsMode.isOn else { return NSApp.terminate(nil) }
        model.windowsMode.shellWindows.first(where: \.isKeyWindow)?.close()
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { menu(quit: false) }

    // 창을 닫아도 단축키로 윈도우 모드를 켤 수 있게 남아 있는다.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// 앱을 끝내면 윈도우에서 도는 것도 모두 끈다. 새 버전으로 바꿔 열 때와, 맥을 끄거나 로그아웃할 때는 막지 않는다.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let isLogout = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
        if AppUpdate.isRestarting || isLogout { return .terminateNow }
        return model.shutDownIfRunning() || model.windowsMode.waitsForWork() ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) { model.windowsMode.shutDown() }

    // MARK: 맥 화면의 메뉴 막대

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
        item.button?.imagePosition = .imageLeading
        item.button?.title = "윈도우"
        item.button?.toolTip = "누르면 하던 윈도우 화면으로 돌아갑니다. 오른쪽 버튼을 누르면 메뉴가 나옵니다."
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
    }

    @objc private func statusItemClicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true,
              let button = statusItem?.button else { return model.enterWindowsMode() }
        menu(quit: true).popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }

    private func menu(quit: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "윈도우로 가기", action: #selector(goToWindows), keyEquivalent: "").target = self
        menu.addItem(withTitle: "윈도우와 공유하는 폴더 열기", action: #selector(showSharedFolder), keyEquivalent: "").target = self
        menu.addItem(withTitle: "윈도우 관리…", action: #selector(showManager), keyEquivalent: "").target = self
        if model.windowsMode.settings.musicKey != nil {
            let item = menu.addItem(withTitle: "디스코드에 유튜브 노래 표시", action: #selector(toggleMusic), keyEquivalent: "")
            item.target = self
            item.state = model.windowsMode.settings.music ? .on : .off
        }
        if quit {
            menu.addItem(.separator())
            menu.addItem(withTitle: "WinRunner 종료", action: #selector(NSApplication.terminate), keyEquivalent: "").target = NSApp
        }
        return menu
    }

    @objc private func toggleMusic() { model.windowsMode.settings.music.toggle() }

    @objc private func goToWindows() { model.enterWindowsMode() }

    @objc private func showSharedFolder() { model.windowsMode.showSharedFolder() }

    // MARK: 윈도우 관리 창

    @objc func showManager() {
        if manager == nil {
            let host = NSHostingController(rootView: ContentView().environment(model).frame(minWidth: 560, minHeight: 300))
            let window = NSWindow(contentViewController: host)
            window.title = "윈도우 관리"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 640, height: 380))
            window.center()
            window.setFrameAutosaveName("manager")
            model.isManagerVisible = { [weak window] in window?.isVisible == true }
            window.collectionBehavior.insert(.moveToActiveSpace)
            #if DEBUG
            SelfTest.dim(window)
            #endif
            manager = window
        }
        if model.windowsMode.isOn { model.windowsMode.leave(hiding: false) }
        manager?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
