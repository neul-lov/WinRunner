import SwiftUI

@main
struct WinRunnerApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("WinRunner", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 720, minHeight: 460)
        }
    }
}
