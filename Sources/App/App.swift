import SwiftUI

@main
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.registerHotKey()
        #if DEBUG
        SelfTest.startIfAsked(model)
        #endif
    }

    // 창을 닫아도 단축키로 윈도우 모드를 켤 수 있게 남아 있는다.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) { model.windowsMode.shutDown() }
}
