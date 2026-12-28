import Core
import SwiftUI

@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains(CommandTab.guardArgument) { return CommandTab.runGuard() }
        WinRunnerApp.main()
    }
}

struct WinRunnerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("WinRunner", id: "main") {
            ContentView()
                .environment(delegate.model)
                .frame(minWidth: 720, minHeight: 460)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    // 주소로 열리면 didFinish보다 먼저 윈도우 모드에 들어가므로 되돌리기는 여기서 한다.
    func applicationWillFinishLaunching(_ notification: Notification) {
        CommandTab.setMac(enabled: true)
        ModeSignal.publish(windowsMode: false)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.registerHotKey()
        model.watchDesktopSwipe()
        #if DEBUG
        SelfTest.startIfAsked(model)
        #endif
    }

    /// 맥 바탕화면의 '윈도우' 아이콘이 winrunner://windows를 연다.
    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.scheme == "winrunner" && $0.host() == "windows" }) { model.enterWindowsMode() }
    }

    // 창을 닫아도 단축키로 윈도우 모드를 켤 수 있게 남아 있는다.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) { model.windowsMode.shutDown() }
}
