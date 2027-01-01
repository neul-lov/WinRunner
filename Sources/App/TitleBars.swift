import AppKit
import Core
import SwiftUI

/// Wine 창 위에 윈도우 모양의 제목 줄을 씌운다.
///
/// 맥용 Wine은 창에 항상 맥 제목 줄을 붙이고 끄는 설정이 없어, 제목 줄 자리에 우리 창을 얹어 따라다니게 한다.
@MainActor
final class TitleBars {
    /// Wine 창에 붙는 맥 제목 줄의 높이. 이 앱의 창(28)과 다르다. macOS 27.3의 Wine 11.23에서 잰 값
    static let height: CGFloat = 32

    @MainActor @Observable
    final class Bar {
        fileprivate(set) var window: BottleWindow
        fileprivate(set) var focused = false
        @ObservationIgnored fileprivate(set) var panel: ModePanel!
        /// 맥 창 번호
        @ObservationIgnored fileprivate var number = 0
        @ObservationIgnored fileprivate var drag: Drag?
        /// 끄는 동안과 놓은 직후에는 화면에서 읽은, 조금 늦은 위치로 되돌리지 않는다.
        @ObservationIgnored fileprivate var holdUntil = Date.distantPast
        fileprivate init(_ window: BottleWindow) { self.window = window }
        var buttonsWidth: CGFloat { CGFloat(46 * (1 + (window.canMaximize || window.canMinimize ? 2 : 0))) }
    }

    /// origin은 화면 왼쪽 위에서 잰 창의 처음 위치
    fileprivate struct Drag {
        var mouse: NSPoint, origin: CGPoint
        var moved = false, restoring = false
        /// 끌린다고 알린 맥 창 번호. 놓으면 이 창에 끝났다고 알린다.
        var target: Int?
    }

    #if DEBUG
    static var testMouse: NSPoint?
    /// 처음 한 번 읽은 뒤에 옮겨 갈 자리
    static var mouseAfterFirst: NSPoint?
    static var mouse: NSPoint {
        defer { if let next = mouseAfterFirst { testMouse = next; mouseAfterFirst = nil } }
        return testMouse ?? NSEvent.mouseLocation
    }
    #else
    static var mouse: NSPoint { NSEvent.mouseLocation }
    #endif

    private(set) var bars: [BottleWindow.ID: Bar] = [:]
    private unowned let mode: WindowsMode

    init(mode: WindowsMode) { self.mode = mode }

    var panelNumbers: Set<Int> { Set(bars.values.map(\.panel.windowNumber)) }

    /// shown은 앞에서 뒤 순서로, 화면에 보이는 Wine 창과 그 맥 창이다.
    func update(_ shown: [(window: BottleWindow, screen: ScreenWindow)], order: [Int], focused: BottleWindow.ID?) {
        let wanted = shown.filter { $0.window.hasCaption && $0.screen.frame.height > Self.height }
        for (id, bar) in bars where !wanted.contains(where: { $0.window.id == id }) {
            // 답이 없는 프로그램의 창을 끌면 도우미가 옛 자리를 알려 짝을 잃는다. 창이 화면에 있으면 놓을 때까지 둔다.
            if let target = bar.drag?.target, order.contains(target) { continue }
            discard(bar)
            bars[id] = nil
        }
        for (window, screen) in wanted {
            let bar = bars[window.id] ?? make(window)
            if bar.window != window { bar.window = window }
            if bar.focused != (focused == window.id) { bar.focused = focused == window.id }
            let frame = mode.flipped(CGRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: Self.height))
            bar.number = screen.number
            if bar.panel.level.rawValue != screen.layer { bar.panel.level = NSWindow.Level(screen.layer) }
            if bar.panel.frame != frame, Date() > bar.holdUntil { bar.panel.setFrame(frame, display: true) }
            // 자기 창 바로 위에 있지 않을 때만 순서를 바꾼다.
            let mine = order.firstIndex(of: bar.panel.windowNumber), its = order.firstIndex(of: screen.number)
            if mine == nil || its == nil || mine! + 1 != its! { bar.panel.order(.above, relativeTo: screen.number) }
        }
    }

    func removeAll() {
        bars.values.forEach(discard)
        bars = [:]
    }

    /// 판의 내용이 bar를, bar가 판을 붙잡고 있어 여기서 끊어야 둘 다 지워진다.
    private func discard(_ bar: Bar) {
        if bar.drag != nil { mode.hint(nil) }
        endDrag(bar)
        bar.panel.close()
        bar.panel = nil
    }

    /// 끌던 창에 끝났다고 꼭 알린다. 알리지 않으면 Wine은 계속 끄는 줄 알고 그 프로그램의 클릭을 모두 버린다.
    private func endDrag(_ bar: Bar) {
        if let target = bar.drag?.target { ModeSignal.drag(window: target, to: nil) }
        bar.drag = nil
    }

    private func make(_ window: BottleWindow) -> Bar {
        let bar = Bar(window)
        let panel = ModePanel(frame: NSRect(x: 0, y: 0, width: 200, height: Self.height), level: .modeWindow,
                              content: TitleBarView(bar: bar).environment(mode))
        panel.appearance = NSAppearance(named: .aqua)
        panel.onMouseDown = { [weak self, weak bar, weak panel] event in
            guard let self, let bar, let panel else { return }
            mode.closeFlyout()
            let onButtons = event.locationInWindow.x > panel.frame.width - bar.buttonsWidth
            if !bar.focused || NSApp.isActive, !onButtons { mode.bring(bar.window) }
            guard event.type == .leftMouseDown, !onButtons else { return }
            if event.clickCount == 2 {
                if bar.window.canMaximize { mode.toggleMaximize(bar.window) }
            } else {
                bar.drag = Drag(mouse: Self.mouse, origin: mode.flipped(panel.frame).origin)
            }
        }
        panel.onMouseDragged = { [weak self, weak bar, weak panel] _ in
            guard let self, let bar, let panel, let drag = bar.drag else { return }
            let mouse = Self.mouse, x = mouse.x - drag.mouse.x, y = drag.mouse.y - mouse.y
            guard drag.moved || abs(x) + abs(y) > 4 else { return }
            bar.drag?.moved = true
            if bar.window.isMaximized {
                // 최대화한 창을 끌면 원래 크기로 돌아온다. 돌아온 크기를 알게 되면 잡은 곳이 커서 밑에 오게 이어서 끈다.
                if !drag.restoring {
                    bar.drag?.restoring = true
                    mode.helper?.send(.restore(bar.window.id))
                }
                return
            }
            if drag.restoring {
                let width = panel.frame.width, inside = min(drag.mouse.x - drag.origin.x, width - bar.buttonsWidth - 20)
                bar.drag = Drag(mouse: mouse, origin: CGPoint(x: mouse.x - max(20, inside), y: mode.flipped(panel.frame).minY), moved: true, target: drag.target)
                return
            }
            // 제목 줄은 바로 옮기고, 창은 같은 자리로 따라오게 한다.
            let spot = mode.clamped(CGPoint(x: drag.origin.x + x, y: drag.origin.y + y))
            panel.setFrameOrigin(mode.flipped(CGRect(origin: spot, size: panel.frame.size)).origin)
            bar.holdUntil = Date().addingTimeInterval(0.2)
            let target = drag.target ?? bar.number
            bar.drag?.target = target
            ModeSignal.drag(window: target, to: spot)
            if bar.window.canResize { mode.hint(mode.snap(at: mouse)) }
        }
        panel.onMouseUp = { [weak self, weak bar] _ in
            guard let self, let bar, let drag = bar.drag else { return }
            endDrag(bar) // 끄는 사이에 최대화됐어도 알린다.
            mode.hint(nil)
            guard drag.moved, !bar.window.isMaximized else { return }
            if bar.window.canResize, let snap = mode.snap(at: Self.mouse) {
                bar.holdUntil = .distantPast
                mode.place(bar.window, snap)
            }
        }
        bar.panel = panel
        bars[window.id] = bar
        return bar
    }
}

struct TitleBarView: View {
    @Environment(WindowsMode.self) private var mode
    let bar: TitleBars.Bar

    var body: some View {
        let window = bar.window, theme = Theme(dark: false)
        HStack(spacing: 8) {
            WindowIcon(executable: window.executable, size: 16)
            Text(window.title)
                .font(.system(size: 12))
                .foregroundStyle(bar.focused ? theme.text : theme.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            CaptionButtons(theme: theme, focused: bar.focused, isMaximized: window.isMaximized,
                           minimize: window.canMinimize ? { mode.helper?.send(.minimize(window.id)) } : nil,
                           maximize: window.canMaximize ? { mode.toggleMaximize(window) } : nil,
                           close: { mode.close(window) },
                           snap: window.canResize ? { mode.place(window, $0) } : nil)
        }
        .padding(.leading, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.mica, in: .rect(topLeadingRadius: window.isMaximized ? 0 : 8, topTrailingRadius: window.isMaximized ? 0 : 8))
        .contentShape(.rect)
    }
}

/// 최소화, 최대화, 닫기 단추. 최대화 단추를 오른쪽 클릭하면 창 정렬 목록이 나온다.
struct CaptionButtons: View {
    let theme: Theme
    let focused: Bool
    let isMaximized: Bool
    let minimize: (() -> Void)?
    let maximize: (() -> Void)?
    let close: () -> Void
    var snap: ((Snap) -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            if minimize != nil || maximize != nil {
                CaptionButton(symbol: "minus", help: "최소화", theme: theme, focused: focused, action: minimize)
                CaptionButton(symbol: isMaximized ? "square.on.square" : "square", help: isMaximized ? "이전 크기로" : "최대화",
                              theme: theme, focused: focused, action: maximize)
                    .contextMenu { if let snap { ForEach(Snap.allCases) { s in Button(s.name) { snap(s) } } } }
            }
            CaptionButton(symbol: "xmark", help: "닫기", theme: theme, focused: focused, isClose: true, action: close)
        }
    }
}

struct CaptionButton: View {
    let symbol: String
    let help: String
    let theme: Theme
    let focused: Bool
    var isClose = false
    var width: CGFloat = 46
    let action: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        Button { action?() } label: {
            Image(systemName: symbol)
                .font(.system(size: isClose ? 11 : 10, weight: .regular))
                .foregroundStyle(hovering && isClose ? .white : focused ? theme.text : theme.secondary)
                .opacity(action == nil ? 0.3 : 1)
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .background(!hovering || action == nil ? .black.opacity(0.001) : isClose ? Color(red: 0.77, green: 0.17, blue: 0.11) : theme.hover)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// 화면을 나눠 창을 놓는 자리
enum Snap: String, CaseIterable, Identifiable {
    case left, right, topLeft, topRight, bottomLeft, bottomRight, full
    var id: String { rawValue }
    var name: String {
        switch self {
        case .left: "왼쪽 절반"
        case .right: "오른쪽 절반"
        case .topLeft: "왼쪽 위"
        case .topRight: "오른쪽 위"
        case .bottomLeft: "왼쪽 아래"
        case .bottomRight: "오른쪽 아래"
        case .full: "최대화"
        }
    }

    func frame(in area: CGRect) -> CGRect {
        let w = (area.width / 2).rounded(), h = (area.height / 2).rounded()
        let right = area.minX + w, low = area.minY + h
        return switch self {
        case .left: CGRect(x: area.minX, y: area.minY, width: w, height: area.height)
        case .right: CGRect(x: right, y: area.minY, width: area.maxX - right, height: area.height)
        case .topLeft: CGRect(x: area.minX, y: area.minY, width: w, height: h)
        case .topRight: CGRect(x: right, y: area.minY, width: area.maxX - right, height: h)
        case .bottomLeft: CGRect(x: area.minX, y: low, width: w, height: area.maxY - low)
        case .bottomRight: CGRect(x: right, y: low, width: area.maxX - right, height: area.maxY - low)
        case .full: area
        }
    }
}
