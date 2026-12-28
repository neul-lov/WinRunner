#if DEBUG
import AppKit
import Carbon.HIToolbox

/// 개발용. WINRUNNER_SELFTEST가 가리키는 파일에 줄을 덧붙이면 그대로 실행한다. 배포 빌드에는 들어가지 않는다.
/// 맥 전체에 마우스나 키보드 입력을 보내지 않고 이 앱의 창에만 이벤트를 넣는다.
///   enter | leave | hotkey | click <판> <x> <y> [횟수] | key <판> <코드> <글자>    (x, y는 판의 왼쪽 위 기준)
@MainActor
enum SelfTest {
    static func startIfAsked(_ model: AppModel) {
        guard let path = ProcessInfo.processInfo.environment["WINRUNNER_SELFTEST"] else { return }
        Task {
            var done = 0
            while true {
                try? await Task.sleep(for: .milliseconds(100))
                let lines = ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n")
                guard lines.count > done else { continue }
                perform(lines[done].split(separator: " ").map(String.init), model)
                done += 1
            }
        }
    }

    private static func perform(_ words: [String], _ model: AppModel) {
        let mode = model.windowsMode
        let panel = words.count > 1 ? ["desktop": mode.desktop, "taskbar": mode.taskbar, "start": mode.start,
                                       "lock": mode.lock][words[1]] ?? nil : nil
        switch words[0] {
        case "enter": model.enterWindowsMode()
        case "leave": mode.leave()
        case "hotkey":
            var event: EventRef?
            CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
            SendEventToEventTarget(event, GetApplicationEventTarget())
        case "click":
            guard let panel, let x = Double(words[2]), let y = Double(words[3]) else { return print("no panel") }
            for count in 1...(words.count > 4 ? Int(words[4])! : 1) {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    NSApp.postEvent(NSEvent.mouseEvent(
                        with: type, location: NSPoint(x: x, y: panel.frame.height - y), modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                        eventNumber: count, clickCount: count, pressure: 1)!, atStart: false)
                }
            }
        case "key":
            guard let panel else { return print("no panel") }
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                panel.sendEvent(NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, characters: words[3], charactersIgnoringModifiers: words[3],
                    isARepeat: false, keyCode: UInt16(words[2])!)!)
            }
        default: break
        }
        print(words.joined(separator: " "), "| on", mode.isOn, "locked", mode.isLocked, "start", mode.isStartOpen,
              "windows", mode.windows.map(\.title))
        fflush(stdout)
    }
}
#endif
