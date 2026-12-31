import AppKit
import SwiftUI

extension NSWindow.Level {
    // 윈도우 모드의 모든 창은 맥의 일반 창(0), Dock(20), 알림(23), 메뉴 막대(24)보다 위에 있어 맥에서 무엇이 떠도 가려진다.
    static let modeDesktop = NSWindow.Level(29)
    /// Wine 창의 높이. engine/winemac-windows-mode.patch의 WINRUNNER_BASE_LEVEL과 같아야 한다. 항상 위에 있는 창은 1 더 높다.
    static let modeWindow = NSWindow.Level(30)
    static let modeOnTop = NSWindow.Level(33) // '항상 위에 표시'를 켠 작업 관리자
    static let modeBar = NSWindow.Level(34)
    static let modeFlyout = NSWindow.Level(35)
    static let modeOverGame = NSWindow.Level(39) // 게임이 연 로그인 페이지처럼 게임 위에 보여야 하는 우리 창
    static let modeLock = NSWindow.Level(39) // 전체 화면 게임(38)보다 위
    static let modeKeeper = NSWindow.Level(41) // WinRunner가 멈췄을 때 따로 여는 작업 관리자. 멈춘 WinRunner의 무엇보다도 위
    static let modeSwitcher = NSWindow.Level(40) // '항상 위'인 전체 화면 게임(39)보다 위
}

/// 윈도우 모드의 화면 조각. 눌러도 앱을 앞으로 가져오지 않아 쓰던 윈도우 창이 초점을 잃지 않는다.
final class ModePanel: NSPanel {
    var onMouseDown: ((NSEvent) -> Void)?
    var onMouseDragged: ((NSEvent) -> Void)?
    var onMouseUp: ((NSEvent) -> Void)?
    var onScroll: ((NSEvent) -> Void)?
    var onKeyDown: ((NSEvent) -> Bool)?
    var onResignKey: (() -> Void)?
    private let takesKeys: Bool

    /// 보이는 창의 불투명도. 투명한 시험에서는 눈에 띄지 않되 0(숨긴 것)과 구별되는 값을 쓴다.
    static var opaque: CGFloat {
        #if DEBUG
        if SelfTest.isInvisible { return 0.002 }
        #endif
        return 1
    }

    init(frame: NSRect, level: NSWindow.Level, takesKeys: Bool = false, content: some View) {
        self.takesKeys = takesKeys
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        collectionBehavior = [.ignoresCycle, .fullScreenNone]
        contentView = FirstClickView(rootView: AnyView(content.ignoresSafeArea()))
        setFrame(frame, display: true)
        #if DEBUG
        SelfTest.dim(self)
        #endif
    }

    override var canBecomeKey: Bool {
        #if DEBUG
        if SelfTest.isInvisible { return false }
        #endif
        return takesKeys
    }
    override var canBecomeMain: Bool { false }
    // 메뉴 막대 자리까지 덮어야 하므로 화면 안으로 밀어 넣지 않게 한다.
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown: if onKeyDown?(event) == true { return }
        case .leftMouseDown, .rightMouseDown:
            NSApp.preventWindowOrdering()
            onMouseDown?(event)
        case .leftMouseDragged: onMouseDragged?(event)
        case .leftMouseUp: onMouseUp?(event)
        case .scrollWheel: onScroll?(event)
        default: break
        }
        super.sendEvent(event)
    }
}

extension NSEvent {
    /// '자연스러운 스크롤' 설정과 관계없이 손가락이 움직인 방향. 오른쪽이 양수다.
    var fingerX: CGFloat { isDirectionInvertedFromDevice ? scrollingDeltaX : -scrollingDeltaX }
}

final class FirstClickView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
