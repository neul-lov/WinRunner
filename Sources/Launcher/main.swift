import AppKit

// 맥 바탕화면에 두는 '윈도우' 아이콘. WinRunner를 열어 바로 윈도우 모드로 들어가게 하고 끝난다.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let path = Bundle.main.object(forInfoDictionaryKey: "WinRunnerApp") as? String ?? ""
NSWorkspace.shared.open([URL(string: "winrunner://windows")!], withApplicationAt: URL(filePath: path),
                        configuration: NSWorkspace.OpenConfiguration()) { _, error in
    DispatchQueue.main.async {
        if error != nil {
            let alert = NSAlert()
            alert.messageText = "WinRunner를 열지 못했습니다"
            alert.informativeText = "이 위치에 앱이 있는지 확인해 주세요.\n\(path)"
            app.activate()
            alert.runModal()
        }
        app.terminate(nil)
    }
}
app.run()
