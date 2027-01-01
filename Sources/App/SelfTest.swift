#if DEBUG
import AppKit
import Carbon.HIToolbox
import Core
import SwiftUI
import notify

/// 개발용. WINRUNNER_SELFTEST가 가리키는 파일에 줄을 덧붙이면 그대로 실행한다. 배포 빌드에는 들어가지 않는다.
/// 맥 전체에 마우스나 키보드 입력을 보내지 않고 이 앱의 창에만 이벤트를 넣는다.
///   enter | leave | hotkey | snap | showdesktop | switch | cancel | hold | runbox | dark | open | click <판> <x> <y> [횟수] | key <판> <코드> <글자>    (x, y는 판의 왼쪽 위 기준)
@MainActor
enum SelfTest {
    static var holdSwitcher = false
    /// 사용자가 맥을 쓰는 동안에도 시험할 수 있게 창을 투명하게 하고, 초점과 단축키를 건드리지 않는다. Wine 창은 투명하게 만드는 시험용 엔진을 쓴다.
    nonisolated static let isInvisible = ProcessInfo.processInfo.environment["WINRUNNER_INVISIBLE"] != nil

    static func hideIfAsked() {
        guard isInvisible else { return }
        func disable(_ type: AnyClass, _ name: String) {
            guard let method = class_getInstanceMethod(type, NSSelectorFromString(name)) else { return print("no method", name) }
            let nothing: @convention(block) (AnyObject) -> Bool = { _ in false }
            method_setImplementation(method, imp_implementationWithBlock(nothing))
        }
        disable(NSApplication.self, "activate")
        disable(NSApplication.self, "activateIgnoringOtherApps:")
        disable(NSRunningApplication.self, "activateFromApplication:options:")
        disable(NSRunningApplication.self, "activateWithOptions:")
        NSApp.setActivationPolicy(.accessory)
    }

    /// 초점을 옮기지 않고 창만 앞으로 부른다. 진짜 앱에서는 macOS의 활성화가 하는 일이고, 시험용 엔진이 이 알림을 따른다.
    static func raise(_ app: NSRunningApplication, all: Bool) {
        var token: Int32 = 0
        let name = ModeSignal.name + ".raise"
        notify_register_check(name, &token)
        notify_set_state(token, UInt64(app.processIdentifier) << 1 | (all ? 1 : 0))
        notify_post(name)
        notify_cancel(token)
    }

    static func dim(_ window: NSWindow) {
        guard isInvisible else { return }
        window.alphaValue = ModePanel.opaque
        window.ignoresMouseEvents = true
        window.collectionBehavior.remove(.moveToActiveSpace)
        window.collectionBehavior.insert(.canJoinAllSpaces) // 시험하는 동안 사용자가 데스크탑을 넘겨도 창이 사라지지 않게 한다.
    }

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
        var panels: [String: NSWindow?] = ["desktop": mode.desktop, "taskbar": mode.taskbar, "lock": mode.lock,
                                           "switcher": mode.switcherPanels.last, "blank": mode.switcherPanels.first, "shutdown": mode.shutdownPanel, "toast": mode.toastPanel, "peek": mode.peekPanel]
        for kind in WindowsMode.Flyout.allCases { panels["\(kind)"] = mode.flyouts[kind] }
        for window in mode.shellWindows { panels[window.kind.name] = window }
        for bar in mode.titleBars.bars.values { panels["bar:" + (bar.window.executable.split(separator: "\\").last?.lowercased() ?? "")] = bar.panel }
        let panel = words.count > 1 ? panels[words[1]] ?? nil : nil
        switch words[0] {
        case "enter": model.enterWindowsMode()
        case "timeenter": // 들어가는 데 걸리는 시간(ms): 화면을 다 그릴 때까지 | 창 목록을 받을 때까지
            mode.leave()
            Task {
                try? await Task.sleep(for: .seconds(2))
                let start = Date()
                func ms() -> Int { Int(Date().timeIntervalSince(start) * 1000) }
                model.enterWindowsMode()
                CATransaction.flush()
                let drawn = ms()
                while !mode.isHelperReady { try? await Task.sleep(for: .milliseconds(5)) }
                print("timeenter", drawn, ms()); fflush(stdout)
            }
        case "leave": mode.leave()
        case "park": mode.leave(parking: true) // 세 손가락으로 다른 데스크탑에 간 것과 같다.
        case "return": mode.returnToParked()
        case "parkedelsewhere": print("elsewhere", mode.isParkedElsewhere)
        case "reopen": _ = NSApp.delegate?.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: false)
        case "unhide": NSApp.unhide(nil) // Command+Tab으로 고른 것과 같다.
        case "dolock": mode.showLock()
        case "unlock": mode.unlock()
        case "manager": mode.openManager()
        case "closemanager": NSApp.windows.first { $0.frameAutosaveName == "manager" }?.close()
        case "watching": print("watching", model.isManagerVisible())
        case "quit": NSApp.terminate(nil)
        case "quitwith": // quitwith <단추 순서>: 종료하고, 묻는 창이 뜨면 적힌 글을 찍고 그 단추를 누른다.
            let index = Int(words[1])!
            let timer = Timer(timeInterval: 1, repeats: false) { _ in
                MainActor.assumeIsolated {
                    func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
                    guard let view = NSApp.modalWindow?.contentView else { return print("quitwith no question") }
                    print("quitwith", all(view).compactMap { ($0 as? NSTextField)?.stringValue }, all(view).compactMap { ($0 as? NSButton)?.title })
                    fflush(stdout)
                    let titles = ["끝나면 종료", "지금 종료", "취소"]
                    all(view).compactMap { $0 as? NSButton }.first { $0.title == titles[index] }?.performClick(nil)
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            NSApp.terminate(nil)
        case "tasks": mode.openTasks()
        case "task": // 작업 관리자에 하는 일: list | details | page <이름> | end <이름> | pick <이름> | expand <이름> | yes | no | speed <초> | key <up|down|delete>
            guard let window = mode.shellWindows.first(where: { $0.kind.name == "tasks" }), case .tasks(let tasks) = window.kind else { return print("no tasks") }
            let name = words.dropFirst(2).joined(separator: " ")
            func group() -> TaskGroup? { tasks.groups.first { $0.name.contains(name) } }
            switch words[1] {
            case "list":
                print("tasks level", window.level.rawValue, "silent", tasks.isWineSilent, "chosen", tasks.selection.map { "\($0)" } ?? "-", "question", tasks.question.map { "\($0)" } ?? "-")
                for g in tasks.groups {
                    print("  \(g.section.name)|\(g.name)|\(g.isHung ? "응답 없음" : "")|cpu \(g.cpu.map { String(format: "%.3f", $0) } ?? "-")|mem \(g.memory >> 20)|gpu \(g.gpu.map { String(format: "%.3f", $0) } ?? "-")|disk \(g.disk.map { "\(Int($0))" } ?? "-")|\(g.processes.map { "\($0.id.pid):\(tasks.status($0))" })")
                }
                print("  machine", tasks.snapshot.machine)
            case "storm": // 쉬지 않고 재면서 막 켜지는 프로세스를 잡는다. 끝에 경로가 이상한 것을 적는다.
                let monitor = TaskMonitor(runner: mode.runner!)
                Task.detached {
                    let end = Date() + Double(name)!
                    var last = TaskSnapshot(), count = 0
                    while Date() < end { last = await monitor.sample(); count += 1 }
                    print("storm", count, last.processes.filter { !$0.path.contains("\\") }.map { "\($0.id.pid):\($0.path):\($0.title)" }); fflush(stdout)
                }
            case "page": TaskManagerModel.Page(rawValue: name).map { tasks.page = $0 }
            case "end": if let g = group() { tasks.end(g) } else { print("no group", name) }
            case "pick": tasks.selection = group().map { .group($0.id) }
            case "expand": if let g = group() { tasks.expanded.insert(g.id) }
            case "yes": tasks.answer(true)
            case "no": tasks.answer(false)
            case "speed": mode.settings.tasksSpeed = Double(name)!
            case "all": tasks.question = .everything
            case "key": name == "delete" ? tasks.endSelected() : tasks.move(by: name == "up" ? -1 : 1)
            default: print("?", words)
            }
            fflush(stdout)
        case "hotkey":
            if let hotKey = model.hotKey { HotKey.fire(hotKey.id) }
        case "snap": Snap(rawValue: words[1]).map(mode.snapFocused)
        case "exec": mode.run(BottleProgram(name: words[1], kind: .terminal, command: words[1], arguments: Array(words.dropFirst(2))))
        case "hide": NSApp.hide(nil)
        case "maximize": if case .shell(let w)? = mode.taskWindows.last { w.toggleMaximize() }
        case "kill": mode.taskWindows.forEach { if case .wine(let w) = $0, w.title.contains(words[1]) { mode.kill(w.executable) } }
        case "go": if let folder = mode.files?.folder(at: words[1]) { mode.openExplorer(folder) }
        case "file": if let files = mode.files { mode.open(files.drive.appending(path: words.dropFirst().joined(separator: " "))) }
        case "refit": mode.rebuild()
        case "closeshell": mode.shellWindows.last?.close()
        case "shells": for w in mode.shellWindows { print("shell", w.kind.name, w.kind.title, w.isMinimizedInMode, w.isMaximizedInMode, w.frame) }
        case "wins": for w in mode.windows { print("win", w.title, w.isDialog, w.isQuiet, w.isMinimized, w.isFocused, w.frame, w.executable) }
        case "backdrop": // 쓸어넘기기에 치워 둔 것이 모두 돌아왔는지
            print("backdrop", ([mode.desktop, mode.taskbar].compactMap { $0 } + mode.shellWindows).map { $0.alphaValue > 0 })
        case "copy": mode.clipboard = (words.dropFirst(2).compactMap { name in mode.files?.drive.appending(path: name) }, words[1] == "move")
        case "explore": // 마지막 탐색기에서: arrow <칸> [shift] | click <순서> [shift|command] | sort <name|date|size> | find <글자> | list <0|1>
            guard case .explorer(let m)? = mode.shellWindows.last(where: { $0.kind.name == "explorer" })?.kind else { return print("no explorer") }
            let ids = m.shown.map(\.id), shift = words.last == "shift"
            switch words.count > 1 ? words[1] : "" {
            case "arrow": m.picked.move(Int(words[2])!, in: ids, extending: shift)
            case "click": m.click(ids[Int(words[2])!], toggling: words.last == "command", extending: shift)
            case "sort": BottleFiles.Order.Key(rawValue: words[2]).map { m.order.choose($0) }
            case "find": m.query = words.dropFirst(2).joined(separator: " ")
            case "list": m.asList = words[2] == "1"
            case "rename": if let url = m.selected.first { mode.rename(url, to: words.dropFirst(2).joined(separator: " ")) }
            default: break
            }
            print("explore", m.shown.map { (m.selection.contains($0.id) ? "*" : "") + $0.name }, "selected", m.selected.count, "columns", m.columns)
        case "trash": mode.trash(words.dropFirst().compactMap { mode.files?.drive.appending(path: $0) }); print("trashed", mode.trashed.map { $0.map(\.old.lastPathComponent) }, "toast", mode.toast ?? "-")
        case "untrash": mode.untrash(); print("trashed", mode.trashed.count, "toast", mode.toast ?? "-")
        case "peek": // peek <단추의 x> <제목> | peek off
            if words[1] == "off" { mode.closePeek() } else { mode.hover(mode.taskWindows.filter { $0.title.contains(words[2]) }, x: Double(words[1])!, inside: true) }
        case "peeks": print("peek", mode.peek?.items.map { "\($0.title) \(mode.previews[$0.id] != nil)" } ?? [], mode.peekPanel?.frame ?? .zero)
        case "previewalpha": // 투명한 시험 창은 그림도 투명하게 찍힌다. 가장 진한 점의 불투명도(0~255)
            for (id, image) in mode.previews {
                guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
                CGContext(data: &bytes, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                    .draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
                print("alpha", id, cg.width, cg.height, stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }.max() ?? 0)
            }
        case "paintpreviews": // 카드가 그림을 제대로 그리는지 볼 때
            for id in mode.previews.keys { mode.previews[id] = NSImage(size: NSSize(width: 400, height: 300), flipped: false) { NSColor.systemOrange.setFill(); $0.fill(); NSColor.white.setFill(); $0.insetBy(dx: 60, dy: 60).fill(); return true } }
        case "hint": mode.hint(Snap(rawValue: words[1]))
        case "step": if case .viewer(let m)? = mode.shellWindows.last?.kind { m.step(Int(words[1])!); print("viewer", m.title) }
        case "seen": for w in mode.shellWindows { if case .viewer(let m) = w.kind { print("seen", m.title, "broken", m.isBroken, "pages", m.document?.pageCount ?? 0, "time", m.player?.currentTime().seconds ?? -1) } }
        case "works": print("works", mode.works.map(\.name), "toast", mode.toast ?? "-", "busy", mode.isBusy)
        case "paste": if let folder = mode.files?.folder(at: words[1]) { mode.paste(into: folder) }
        case "startmenu": mode.toggle(.start)
        case "shutdown": mode.shutDownWindows()
        case "cancelshutdown": mode.cancelShutdown()
        case "forceshutdown": mode.forceShutdown()
        case "toast": print("toast", mode.toast ?? "-")
        case "say": mode.show(words.dropFirst().joined(separator: " "), seconds: 6)
        case "front": // 우리 창과 Wine 창이 겹친 순서. 앞에서부터
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            print("front", list.filter { (29...41).contains($0[kCGWindowLayer as String] as? Int ?? 0) || $0[kCGWindowOwnerName as String] as? String == "wine" }.map {
                "\($0[kCGWindowLayer as String] ?? 0):\($0[kCGWindowOwnerName as String] ?? "-"):\((CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! NSDictionary) ?? .zero))" })
        case "tray": print("tray", mode.tray.map { "\($0.name)|\($0.executable)|\(mode.trayImages[$0.id] != nil)" }); fflush(stdout)
        case "press": // press <몇 번째> <right|left> <횟수>
            guard let panel = mode.flyouts[.tray], mode.tray.indices.contains(Int(words[1])!) else { return print("no tray") }
            mode.press(mode.tray[Int(words[1])!], right: words[2] == "right", clicks: Int(words[3])!, at: NSPoint(x: panel.frame.midX, y: panel.frame.midY))
        case "input": print("input", mode.status.inputLetter ?? "-")
        case "import": if let folder = mode.files?.folder(at: words[1]) { mode.importFromMac(words.dropFirst(2).map { URL(filePath: $0) }, into: folder) }
        case "unpack": if let file = mode.files?.drive.appending(path: words.dropFirst().joined(separator: " ")) { mode.unpack(file) }
        case "filemenu": // filemenu <번호 또는 -> <C:부터의 경로>: 그 파일의 오른쪽 메뉴를 찍고, 번호가 있으면 그 항목을 누른다.
            let file = mode.files?.drive.appending(path: words.dropFirst(2).joined(separator: " "))
            guard let file, let item = (try? mode.files?.list(file.deletingLastPathComponent()))?.first(where: { $0.name == file.lastPathComponent }) else { return print("filemenu no file") }
            let menu = NSHostingMenu(rootView: FileMenu(urls: [item.url], open: {}, rename: {}).environment(mode))
            menu.update()
            print("filemenu", menu.items.map(\.title))
            if let index = Int(words[1]) { menu.performActionForItem(at: index) }
        case "stopunpack": mode.unpacking.values.forEach { $0.cancel() }
        case "behind": mode.markFromBehind()
        case "flyout": WindowsMode.Flyout.allCases.first { "\($0)" == words[1] }.map(mode.toggle)
        case "clipboard": print("clipboard", mode.clipboard?.urls.map(\.lastPathComponent) ?? [])
        case "showdesktop": mode.showDesktop()
        case "runbox": mode.openShell(.run)
        case "tab": mode.fireCommandTab()
        case "macswipe", "swipe": // 손가락이 움직인 거리. 여러 조각으로 나눠 보낸다.
            let total = Double(words[1])!
            for step in 0..<10 {
                let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(-total / 10), wheel3: 0)!
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: step == 0 ? 1 : step == 9 && words.count < 3 ? 4 : 2)
                guard let event = NSEvent(cgEvent: cg) else { return print("no event") }
                if words[0] == "swipe" { mode.lock?.onScroll?(event) } else { model.scrolled(event, overDesktop: true) }
            }
        case "hold": holdSwitcher = words[1] == "1"
        case "switch": mode.switchWindow(by: 1)
        case "closecard": mode.closeInSwitcher(at: words.count > 1 ? Int(words[1]) : nil) // 숫자가 없으면 Delete를 누른 것과 같다.
        case "stack": print("stack", mode.stackTitles) // 화면에 보이는 순서, 작업 표시줄의 순서, 입력을 받을 창
        case "cards": if let s = mode.switcher { print("cards", s.index, s.items.map { "|" + $0.title }.joined()) }
        case "switchframe": // 고른 카드의 왼쪽 위와 너비(전환 화면의 왼쪽 위 기준)
            guard let (_, index, layout) = mode.switcher, let row = layout.rows.firstIndex(where: { $0.contains(index) }) else { return }
            let gap = SwitcherLayout.spacing, widths = layout.sizes[layout.rows[row]].map { $0.width + gap }, before = layout.sizes[layout.rows[row].lowerBound..<index].map { $0.width + gap }
            print("switchframe", (layout.size.width - widths.reduce(-gap, +)) / 2 + before.reduce(0, +),
                  SwitcherLayout.padding + CGFloat(row) * (layout.sizes[index].height + SwitcherLayout.title + gap), layout.sizes[index].width)
        case "cancel": mode.closeSwitcher() // 전환 화면에서 Esc를 누른 것과 같다.
        case "dark": mode.settings.dark = words[1] == "1"
        case "open": (BottleProgram.builtIn + mode.catalog.installed).first { $0.name == words.dropFirst().joined(separator: " ") }.map(mode.run)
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
        case "image": // image <판> <파일>
            guard let view = panel?.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return print("no panel") }
            view.cacheDisplay(in: view.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(filePath: words[2]))
        case "minimize": mode.taskWindows.filter { $0.title.contains(words[1]) }.forEach(mode.minimize)
        case "bring": mode.taskWindows.first { $0.title.contains(words[1]) }.map(mode.bring)
        case "catalog": print("catalog", mode.catalog.installed.map(\.name))
        case "visit": // 마지막 인터넷 창에서 연다.
            if case .browser(let model)? = mode.shellWindows.last?.kind { model.open(words[1]) }
        case "frame": // 마지막 인터넷 창의 페이지에 숨은 틀을 넣는다.
            if case .browser(let model)? = mode.shellWindows.last?.kind {
                model.view.evaluateJavaScript("var f=document.createElement('iframe'); f.src='\(words[1])'; document.body.appendChild(f); 1")
            }
        case "page":
            if case .browser(let model)? = mode.shellWindows.last?.kind {
                print("page", model.title, model.address, model.problem ?? "-", model.items.map { "\($0.file.path) \($0.state)" })
            }
        case "shelldrag": // 마지막 창의 제목 줄을 잡고 옮긴다.
            guard let w = mode.shellWindows.last, let dx = Double(words[1]), let dy = Double(words[2]) else { return }
            let start = NSPoint(x: w.frame.minX + 100, y: w.frame.maxY - 16)
            func event(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: NSPoint(x: 100, y: w.frame.height - 16), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            TitleBars.testMouse = start
            let down = event(.leftMouseDown), moved = event(.leftMouseDragged), up = event(.leftMouseUp)
            NSApp.postEvent(moved, atStart: false)
            NSApp.postEvent(up, atStart: false)
            TitleBars.mouseAfterFirst = NSPoint(x: start.x + dx, y: start.y - dy)
            w.sendEvent(down)
            TitleBars.testMouse = nil
            print("shelldrag", w.frame, w.isMaximizedInMode)
        case "drag": // drag <판> <x> <y> [초]: 제목 줄을 1초 동안 끌면서 제목 줄과 창이 벌어진 거리를 잰다. 초를 적으면 놓기 전에 그만큼 가만히 잡고, 제목 줄이 남아 있는지 본다.
            guard let panel = panel as? ModePanel, let dx = Double(words[2]), let dy = Double(words[3]) else { return print("no panel") }
            let start = NSPoint(x: panel.frame.minX + 100, y: panel.frame.midY)
            func send(_ type: NSEvent.EventType, _ mouse: NSPoint) {
                TitleBars.testMouse = mouse
                panel.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: 100, y: 16), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
            }
            func gap() -> Double {
                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
                let below = list.drop { $0[kCGWindowNumber as String] as? Int != panel.windowNumber }.dropFirst().first
                guard let below, let frame = CGRect(dictionaryRepresentation: below[kCGWindowBounds as String] as! NSDictionary) else { return -1 }
                let top = mode.flipped(panel.frame)
                return hypot(frame.minX - top.minX, frame.minY - top.minY)
            }
            Task {
                send(.leftMouseDown, start)
                var gaps: [Double] = []
                for step in 1...60 {
                    send(.leftMouseDragged, NSPoint(x: start.x + dx * Double(step) / 60, y: start.y - dy * Double(step) / 60))
                    try? await Task.sleep(for: .milliseconds(16))
                    gaps.append(gap())
                }
                if words.count > 4, let hold = Double(words[4]) {
                    try? await Task.sleep(for: .seconds(hold))
                    print("drag hold", panel.isVisible ? "kept" : "gone")
                }
                send(.leftMouseUp, TitleBars.testMouse!)
                TitleBars.testMouse = nil
                try? await Task.sleep(for: .milliseconds(500))
                gaps.sort()
                print("drag median", gaps[30], "p95", gaps[56], "max", gaps[59], "after", gap(), "frame", mode.flipped(panel.frame))
                fflush(stdout)
            }
        case "field", "list": // field <몇 번째> <글자> <키>..., list - - <키>...: 마지막 창의 글칸(list면 글칸 밖)에 커서를 두고 키를 누른다. 키는 코드나 c코드(Command)
            guard let window = mode.shellWindows.last else { return print("no window") }
            func fields(_ view: NSView) -> [NSTextField] { ((view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? []) + view.subviews.flatMap(fields) }
            let all = window.contentView.map(fields) ?? [], field = words[0] == "field" ? all[Int(words[1])!] : nil
            let codes = ["36": "\r", "51": "\u{7f}", "117": "\u{F728}", "123": "\u{F702}", "124": "\u{F703}", "125": "\u{F701}", "126": "\u{F700}", "0": "a", "8": "c", "9": "v", "7": "x", "6": "z"]
            if let field { window.makeFirstResponder(field) }
            let hangul = ["8": "ㅊ", "0": "ㅁ", "9": "ㅍ", "7": "ㅌ", "6": "ㅋ"] // h코드: 한글 상태에서 Command와 함께 누른 것. 맥이 이렇게 보낸다.
            for word in (field == nil ? [] : [words[2]]) + words.dropFirst(3) {
                let command = (word.hasPrefix("c") || word.hasPrefix("h")) && word.count > 1, code = command ? String(word.dropFirst()) : word, text = codes[code] ?? word
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: command ? .command : [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                 context: nil, characters: text, charactersIgnoringModifiers: word.hasPrefix("h") ? hangul[code] ?? text : text, isARepeat: false, keyCode: UInt16(code) ?? 0)!
                    if !command || !window.performKeyEquivalent(with: event) { window.sendEvent(event) } // 앱이 앞에 있을 때 NSApp이 하는 순서
                }
                print("  ", words[0], all.count, "after", word, "|" + (field?.stringValue ?? "") + "|", window.kind.title, "responder", window.firstResponder.map { "\(type(of: $0))" } ?? "-"); fflush(stdout)
            }
        case "files": // 마지막 탐색기에서 고른 것. files <이름>이면 고른다.
            guard case .explorer(let model)? = mode.shellWindows.last?.kind else { return print("no explorer") }
            if words.count > 1 { model.selection = Set(model.items.filter { $0.url.lastPathComponent == words[1] }.map(\.id)) }
            print("files", model.folder.lastPathComponent, model.selection.map { ($0 as NSString).lastPathComponent }, model.items.count, "clip", mode.clipboard?.urls.map(\.lastPathComponent) ?? [])
        case "key":
            guard let panel else { return print("no panel") }
            let text = words[2] == "36" ? "\r" : words[3]
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                panel.sendEvent(NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                    isARepeat: false, keyCode: UInt16(words[2])!)!)
            }
        default: break
        }
        print(words.joined(separator: " "), "| on", mode.isOn, "locked", mode.isLocked, "flyout", mode.flyout.map { "\($0)" } ?? "-",
              "game", mode.isGaming, "switcher", mode.switcher.map { "\($0.index)/\($0.items.count)" } ?? "-", "macTab", CommandTab.isMacEnabled, "overDesktop", AppModel.isPointerOverDesktop, "active", NSApp.isActive, "key", NSApp.keyWindow?.title ?? "-", "front", NSWorkspace.shared.frontmostApplication?.localizedName ?? "-", "focused", mode.taskWindows.first { $0.id == mode.focused }?.title ?? "-",
              "shutdown", mode.shutdown.map { "\($0)" } ?? "-", "windows", mode.taskWindows.map(\.title), "panels", panels.keys.sorted())
        fflush(stdout)
    }
}
#endif
