import AppKit

/// 앱을 새로 만들어도 켜져 있던 옛 앱이 계속 쓰이는 일을 막는다. 맥 화면에 있다가 윈도우로 들어가려 할 때 새 앱으로 바꿔 연다.
@MainActor
enum AppUpdate {
    private static var started: Date?
    private(set) static var isRestarting = false

    private static var current: Date? {
        guard let path = Bundle.main.executablePath else { return nil }
        return try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date
    }

    static func remember() { started = current }

    /// 파일이 바뀌었으면 이 앱이 끝난 뒤 새 앱이 열리게 하고 끝낸다.
    static func restartIfNeeded() -> Bool {
        guard let started, let current, current != started else { return false }
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        // 옛 앱이 끝나면서 '맥 화면'이라고 알리므로, 겹치지 않게 기다린다.
        var options: [String] = []
        #if DEBUG
        // 시험용 앱은 다시 열려도 투명해야 한다.
        options = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("WINRUNNER_") }.flatMap { ["--env", "\($0.key)=\($0.value)"] }
        #endif
        process.arguments = ["-c", "pid=$1; shift; while kill -0 \"$pid\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$@\"",
                             "sh", String(getpid()), Bundle.main.bundlePath] + options
        guard (try? process.run()) != nil else { return false }
        isRestarting = true
        NSApp.terminate(nil)
        return true
    }
}
