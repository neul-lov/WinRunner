import AppKit
import Carbon.HIToolbox
import Core
import SwiftUI

/// 이 앱이 직접 그리는, 윈도우처럼 생긴 창.
/// Wine 프로그램이 활성일 때 macOS는 뒤에 있는 앱의 활성화 요청을 거절하므로, 앱이 활성이 아니어도 키보드를 받는 패널로 만든다.
@MainActor @Observable
final class ShellWindow: NSPanel {
    enum Kind {
        case explorer(ExplorerModel), browser(BrowserModel), tasks(TaskManagerModel), viewer(ViewerModel), settings, run, password(PasswordRequest)

        var name: String {
            switch self { case .explorer: "explorer"; case .browser: "browser"; case .tasks: "tasks"; case .viewer: "viewer"; case .settings: "settings"; case .run: "run"; case .password: "password" }
        }
        @MainActor var title: String {
            switch self { case .explorer(let model): model.title; case .browser(let model): model.title; case .tasks: "작업 관리자"; case .viewer(let model): model.title; case .settings: "설정"; case .run: "실행"; case .password: "암호 입력" }
        }
        var size: NSSize {
            switch self {
            case .explorer: NSSize(width: 980, height: 600)
            case .browser: NSSize(width: 1180, height: 760)
            case .tasks: NSSize(width: 960, height: 640)
            case .viewer: NSSize(width: 980, height: 680)
            case .settings: NSSize(width: 900, height: 600)
            case .run: NSSize(width: 420, height: 190)
            case .password: NSSize(width: 420, height: 210)
            }
        }
        var icon: BottleProgram.Kind {
            switch self { case .explorer: .files; case .browser: .browser; case .tasks: .tasks; case .viewer: .viewer; case .settings: .settings; case .run: .terminal; case .password: .files }
        }
    }

    @ObservationIgnored let kind: Kind
    /// 창마다 다른 번호. 닫은 창의 메모리 자리를 새 창이 물려받을 수 있어 주소로는 구별하지 못한다.
    @ObservationIgnored let id: Int
    private static var lastID = 0
    var isMinimizedInMode = false
    private(set) var isKey = false
    var isOverGame: Bool { level >= .modeOverGame && !isMinimizedInMode }
    private(set) var isMaximizedInMode = false
    @ObservationIgnored private var area: NSRect
    @ObservationIgnored private var frameBefore: NSRect?
    /// 최대화하지 않았을 때의 자리
    var normalFrame: NSRect { isMaximizedInMode ? frameBefore ?? frame : frame }
    @ObservationIgnored private weak var mode: WindowsMode?

    init(kind: Kind, area: NSRect, offset: CGFloat, mode: WindowsMode) {
        self.kind = kind
        Self.lastID += 1
        id = Self.lastID
        self.area = area
        self.mode = mode
        let size = NSSize(width: min(kind.size.width, area.width - 40), height: min(kind.size.height, area.height - 40))
        let frame: NSRect
        if case .run = kind {
            frame = NSRect(x: area.minX + 16, y: area.minY + 16, width: size.width, height: size.height)
        } else {
            frame = NSRect(x: area.midX - size.width / 2 + offset, y: area.midY - size.height / 2 - offset, width: size.width, height: size.height)
        }
        super.init(contentRect: frame, styleMask: resizable(kind) ? [.borderless, .nonactivatingPanel, .resizable] : [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .modeWindow
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        minSize = NSSize(width: 480, height: 320)
        // 다른 데스크탑에서 다시 들어와도 지금 바탕화면 위에 나온다. 없으면 처음 만든 데스크탑에만 나온다.
        collectionBehavior = [.fullScreenNone, .moveToActiveSpace]
        contentView = FirstClickView(rootView: AnyView(ShellWindowView(window: self).environment(mode)))
        setFrame(frame, display: true)
        #if DEBUG
        SelfTest.dim(self)
        #endif
    }

    override var canBecomeKey: Bool {
        #if DEBUG
        if SelfTest.isInvisible { return false }
        #endif
        return true
    }
    override var canBecomeMain: Bool { true }

    override func becomeKey() { super.becomeKey(); isKey = true }
    override func resignKey() { super.resignKey(); isKey = false }

    override func close() {
        switch kind { case .browser(let model): model.stop(); case .tasks(let model): model.stop(); case .viewer(let model): model.stop(); default: break }
        super.close()
        mode?.shellClosed(self)
        // 창과 그 안의 화면이 서로를 붙잡고 있어, 끊지 않으면 닫은 창이 앱을 끌 때까지 남아 계속 폴더를 읽는다.
        // 닫기 단추를 누른 것을 처리하는 중인 화면이 바로 사라지지 않게 한다.
        Task { contentView = nil }
    }

    func toggleMaximize() {
        guard resizable(kind) else { return }
        let target = isMaximizedInMode ? normalFrame : area
        if !isMaximizedInMode { frameBefore = frame }
        isMaximizedInMode.toggle()
        setFrame(target, display: true)
    }

    func place(_ snap: Snap) {
        guard resizable(kind), let mode else { return }
        if snap == .full { if !isMaximizedInMode { toggleMaximize() }; return }
        isMaximizedInMode = false
        setFrame(mode.flipped(snap.frame(in: mode.flipped(area))), display: true)
    }

    /// 화면이 바뀌면 새 화면 안에 맞춘다.
    func refit(to area: NSRect) {
        let normal = normalFrame
        self.area = area
        restore(frame: normal, maximized: isMaximizedInMode)
    }

    func restore(frame: NSRect, maximized: Bool) {
        let size = NSSize(width: min(frame.width, area.width), height: min(frame.height, area.height))
        let spot = NSPoint(x: max(area.minX, min(frame.minX, area.maxX - size.width)), y: max(area.minY, min(frame.minY, area.maxY - size.height)))
        isMaximizedInMode = false
        setFrame(NSRect(origin: spot, size: size), display: true)
        if maximized { toggleMaximize() }
    }

    /// 제목 줄을 잡고 끄는 동안 창을 옮긴다. 최대화한 창은 원래 크기로 돌아와 커서를 따라온다.
    private func drag() {
        guard let mode else { return }
        let start = TitleBars.mouse, before = normalFrame
        var origin = frame.origin, moved = false
        while let event = nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), event.type != .leftMouseUp {
            let mouse = TitleBars.mouse
            guard moved || abs(mouse.x - start.x) + abs(mouse.y - start.y) > 4 else { continue }
            if !moved, isMaximizedInMode {
                let ratio = (start.x - frame.minX) / frame.width, top = start.y - frame.maxY
                toggleMaximize()
                origin = NSPoint(x: start.x - frame.width * ratio, y: start.y - top - frame.height)
            }
            moved = true
            let wanted = NSRect(x: origin.x + mouse.x - start.x, y: origin.y + mouse.y - start.y, width: frame.width, height: frame.height)
            let spot = mode.clamped(mode.flipped(wanted).origin)
            setFrameOrigin(mode.flipped(CGRect(origin: spot, size: frame.size)).origin)
            if resizable(kind) { mode.hint(mode.snap(at: mouse)) }
        }
        mode.hint(nil)
        guard moved, resizable(kind), let snap = mode.snap(at: TitleBars.mouse) else { return }
        place(snap)
        if snap == .full { frameBefore = before }
    }

    /// 지금 처리하는 키를 글칸에서 눌렀는지. SwiftUI는 글칸이 쓰는 키도 바깥 화면의 onKeyPress에 먼저 준다.
    @ObservationIgnored private(set) static var isTyping = false
    /// 지금 처리하는 키의 자리
    @ObservationIgnored fileprivate static var keyCode: UInt16 = 0

    private func remember(_ event: NSEvent) {
        Self.isTyping = firstResponder is NSText
        Self.keyCode = event.keyCode
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown { remember(event) }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown { remember(event) }
        // 제목 줄을 끌어 옮기기. 단추 자리는 SwiftUI가 받는다.
        if event.type == .leftMouseDown, event.locationInWindow.y > frame.height - 32,
           event.locationInWindow.x < frame.width - (resizable(kind) ? 138 : 46), event.locationInWindow.y < frame.height - 4 {
            if !isKeyWindow { NSApp.activate(); makeKeyAndOrderFront(nil) }
            if event.clickCount == 2 { return toggleMaximize() }
            return drag()
        }
        super.sendEvent(event)
    }
}

private func resizable(_ kind: ShellWindow.Kind) -> Bool {
    switch kind { case .run, .password: false; default: true }
}

private struct ShellWindowView: View {
    @Environment(WindowsMode.self) private var mode
    let window: ShellWindow

    var body: some View {
        let theme = mode.settings.theme
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ProgramIcon(kind: window.kind.icon, size: 16)
                Text(window.kind.title).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 0)
                CaptionButtons(theme: theme, focused: window.isKey, isMaximized: window.isMaximizedInMode,
                               minimize: resizable(window.kind) && mode.keeper == nil ? { mode.minimize(.shell(window)) } : nil,
                               maximize: resizable(window.kind) ? { window.toggleMaximize() } : nil,
                               close: { window.close() },
                               snap: resizable(window.kind) && mode.keeper == nil ? { window.place($0) } : nil)
            }
            .padding(.leading, 12)
            .frame(height: 32)
            Group {
                switch window.kind {
                case .explorer(let model): ExplorerView(model: model)
                case .browser(let model): BrowserView(model: model)
                case .tasks(let model): TaskManagerView(model: model)
                case .viewer(let model): ViewerView(model: model)
                case .settings: SettingsView()
                case .run: RunView(window: window)
                case .password(let request): PasswordView(window: window, request: request)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(theme.text)
        .background(theme.mica)
        .clipShape(.rect(cornerRadius: window.isMaximizedInMode ? 0 : 8))
        .overlay { RoundedRectangle(cornerRadius: window.isMaximizedInMode ? 0 : 8).strokeBorder(theme.line) }
        .environment(\.colorScheme, theme.dark ? .dark : .light)
    }
}

struct RunView: View {
    @Environment(WindowsMode.self) private var mode
    let window: ShellWindow
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("프로그램, 폴더 또는 문서 이름을 입력하면 엽니다.").font(.system(size: 12))
            HStack {
                Text("열기:").font(.system(size: 12))
                TextField("", text: $text).textFieldStyle(.roundedBorder).focused($focused).onSubmit(open)
            }
            HStack {
                Spacer()
                Button("확인", action: open).disabled(text.isEmpty)
                Button("취소") { window.close() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .onAppear { focused = true }
    }

    private func open() {
        let value = text.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return }
        window.close()
        if ["http://", "https://", "www."].contains(where: value.lowercased().hasPrefix), let url = WebAddress.url(for: value) { return mode.openPage(url) }
        if let folder = mode.files?.folder(at: value) { return mode.openExplorer(folder) }
        if ["taskmgr", "taskmgr.exe"].contains(value.lowercased()) { return mode.openTasks() }
        let typed = BottleProgram.command(typed: value) { mode.files?.exists($0) == true }
        mode.run(BottleProgram(name: typed.program, kind: .terminal, command: "start.exe", arguments: [typed.program] + typed.arguments))
    }
}

/// 암호가 걸린 압축 파일
struct PasswordRequest {
    let file: URL
    /// 넣은 암호가 틀려서 다시 묻는 것인지
    let again: Bool
    let answer: @MainActor (String) -> Void
}

struct PasswordView: View {
    let window: ShellWindow
    let request: PasswordRequest
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("'\(request.file.lastPathComponent)'에 암호가 걸려 있습니다.").font(.system(size: 12)).lineLimit(2)
            HStack {
                Text("암호:").font(.system(size: 12))
                SecureField("", text: $text).textFieldStyle(.roundedBorder).focused($focused).onSubmit(answer)
            }
            HStack {
                if request.again { Text("암호가 맞지 않습니다.").font(.system(size: 12)).foregroundStyle(.red) }
                Spacer()
                Button("확인", action: answer).disabled(text.isEmpty)
                Button("취소") { window.close() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .onAppear { focused = true }
    }

    private func answer() {
        guard !text.isEmpty else { return }
        window.close()
        request.answer(text)
    }
}

struct SettingsView: View {
    @Environment(WindowsMode.self) private var mode
    @State private var page = Page.personal

    enum Page: String, CaseIterable, Identifiable {
        case personal = "개인 설정", apps = "앱", keys = "단축키", system = "시스템"
        var id: String { rawValue }
        var symbol: String {
            switch self { case .personal: "paintbrush"; case .apps: "square.grid.2x2"; case .keys: "keyboard"; case .system: "display" }
        }
    }

    var body: some View {
        let theme = mode.settings.theme
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Page.allCases) { item in
                    Button { page = item } label: {
                        Label(item.rawValue, systemImage: item.symbol)
                            .font(.system(size: 13))
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .background(page == item ? theme.hover : .black.opacity(0.001), in: .rect(cornerRadius: 4))
                            .overlay(alignment: .leading) {
                                if page == item { Capsule().fill(theme.accent).frame(width: 3, height: 16) }
                            }
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .frame(width: 220)
            .padding(12)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(page.rawValue).font(.system(size: 24, weight: .semibold)).padding(.bottom, 10)
                    content(theme)
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private func content(_ theme: Theme) -> some View {
        @Bindable var settings = mode.settings
        switch page {
        case .personal:
            SettingRow(title: "배경") {
                HStack {
                    ForEach(ShellSettings.Background.allCases) { item in
                        Button { settings.background = item } label: {
                            Wallpaper(style: item).frame(width: 84, height: 52).clipShape(.rect(cornerRadius: 5))
                                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(settings.background == item ? theme.accent : .clear, lineWidth: 3) }
                        }
                        .buttonStyle(.plain)
                        .help(item.name)
                    }
                }
            }
            SettingRow(title: "색 모드", detail: "작업 표시줄, 시작 메뉴, 탐색기, 설정에 적용됩니다.") {
                Picker("", selection: $settings.dark) { Text("밝게").tag(false); Text("어둡게").tag(true) }.pickerStyle(.segmented).fixedSize()
            }
            SettingRow(title: "작업 표시줄 맞춤") {
                Picker("", selection: $settings.centered) { Text("왼쪽").tag(false); Text("가운데").tag(true) }.pickerStyle(.segmented).fixedSize()
                    .onChange(of: settings.centered) { mode.rebuild() }
            }
            SettingRow(title: "윈도우 제목 줄", detail: "끄면 프로그램 창에 맥의 빨강, 노랑, 초록 단추가 보입니다.") {
                Toggle("", isOn: $settings.titleBars).toggleStyle(.switch).labelsHidden()
            }
        case .apps:
            SettingRow(title: "디스코드에 게임 표시", detail: "맥의 디스코드가 켜져 있으면 하는 스팀 게임의 이름과 시간이 프로필에 뜹니다. 숨길 게임은 아래에서 끄세요.") {
                Toggle("", isOn: $settings.discord).toggleStyle(.switch).labelsHidden()
            }
            SettingRow(title: "디스코드에 유튜브 노래 표시", detail: settings.musicKey == nil
                ? "맥의 브라우저에 유튜브용 스크립트를 넣어야 합니다. WinRunner의 scripts/youtube-script.sh가 넣습니다."
                : "맥의 유튜브에서 듣는 노래의 제목, 썸네일, 재생바가 프로필에 뜹니다. 맥 메뉴 막대의 '윈도우'를 오른쪽 클릭해도 끌 수 있습니다.") {
                Toggle("", isOn: $settings.music).toggleStyle(.switch).labelsHidden().disabled(settings.musicKey == nil)
            }
            if settings.music, settings.musicKey != nil {
                SettingRow(title: "음악이 아닌 유튜브 영상도 표시", detail: "끄면 유튜브에 '음악'으로 올라온 영상만 뜹니다. 일부 공개와 비공개 영상은 늘 숨깁니다.") {
                    Toggle("", isOn: $settings.musicVideos).toggleStyle(.switch).labelsHidden()
                }
            }
            if settings.discord || settings.music && settings.musicKey != nil {
                SettingRow(title: "디스코드 애플리케이션 ID", detail: "디스코드 개발자 페이지에서 만든 애플리케이션의 숫자 ID입니다. 비어 있으면 표시하지 않습니다.") {
                    TextField("숫자 ID", text: $settings.discordApp).textFieldStyle(.roundedBorder).frame(width: 190)
                }
            }
            if settings.discord {
                ForEach(mode.runner?.steamGames() ?? []) { game in
                    SettingRow(title: "프로필에 표시: \(game.name)") {
                        Toggle("", isOn: Binding { !settings.discordHidden.contains(game.id) } set: { on in
                            if on { settings.discordHidden.remove(game.id) } else { settings.discordHidden.insert(game.id) }
                        }).toggleStyle(.switch).labelsHidden()
                    }
                }
            }
            if let runner = mode.runner, runner.engine.upscales {
                ForEach(runner.steamGames()) { game in
                    SettingRow(title: "화면 선명하게 키우기: \(game.name)", detail: "끄면 맥이 덜 일합니다. 게임을 껐다 켜면 적용됩니다.") {
                        Toggle("", isOn: Binding { settings.upscaleOff[game.id] == nil } set: { on in
                            let programs = on ? [] : runner.programs(of: game)
                            if on || !programs.isEmpty { settings.upscaleOff[game.id] = on ? nil : programs }
                            runner.writeGameGraphics(off: settings.upscaleOff)
                        }).toggleStyle(.switch).labelsHidden()
                    }
                }
            }
            SettingRow(title: "설치된 앱", detail: "프로그램 제거 창을 엽니다.") {
                Button("프로그램 제거") {
                    mode.run(BottleProgram(name: "프로그램 제거", kind: .control, command: "uninstaller.exe", arguments: []))
                }
            }
            SettingRow(title: "맥에서 파일 가져오기", detail: "다운로드 폴더로 복사합니다. 믿을 수 있는 곳에서 받은 파일만 실행하세요.") {
                Button("파일 고르기") { if let files = mode.files { mode.importFromMac(into: files.userFolder("Downloads")) } }
            }
            ForEach(mode.catalog.installed) { program in
                SettingRow(title: program.name) { ProgramIcon(program: program, size: 24) }
            }
        case .keys:
            ForEach(Self.keys, id: \.0) { key, what in
                SettingRow(title: what) { Text(key).font(.system(size: 12, design: .monospaced)) }
            }
            Text("전체 화면 게임을 하는 동안에는 '맥으로', '작업 관리자', Command+Tab만 동작합니다.").font(.system(size: 12)).foregroundStyle(theme.secondary)
        case .system:
            if let runner = mode.runner {
                SettingRow(title: "윈도우 호환 엔진") { Text("\(runner.engine.manifest.name) \(runner.engine.manifest.version)") }
                SettingRow(title: "맥 폴더 연결", detail: "꺼져 있으면 윈도우 프로그램이 맥의 개인 폴더를 열 수 없습니다.") {
                    Text(runner.bottle.config.macFolderAccess ? "켜짐" : "꺼짐")
                }
            }
        }
    }

    static let keys = [
        ("Control+Option+M", "맥과 윈도우 오가기"), ("Command+Shift+Esc", "작업 관리자 (게임이 멈춰도 열림, Delete로 끝내기)"), ("Control+Esc", "시작 메뉴"), ("Command+Tab, Option+Tab", "창 전환 (Delete로 창 닫기)"),
        ("Control+Option+D", "바탕화면 보기"), ("Control+Option+E", "파일 탐색기"), ("Control+Option+R", "실행"),
        ("Command+C, V, X, A, Z", "윈도우 프로그램에서도 복사, 붙여넣기, 잘라내기, 모두 선택, 되돌리기"),
        ("Control+Option+L", "잠금화면"), ("Control+Option+방향키", "창을 절반에 놓기, 최대화, 최소화"),
    ]
}

struct SettingRow<Control: View>: View {
    @Environment(WindowsMode.self) private var mode
    let title: String
    var detail: String?
    @ViewBuilder let control: Control

    var body: some View {
        let theme = mode.settings.theme
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(theme.secondary) }
            }
            Spacer()
            control.font(.system(size: 12))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 56)
        .background(theme.layer, in: .rect(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(theme.line) }
    }
}

extension KeyPress {
    /// 맥 키보드의 지우기 키. 실제로 누르면 KeyEquivalent.delete(\u{8})가 아니라 \u{7F}이 온다.
    var isDelete: Bool { key == .delete || key == "\u{7F}" }

    /// Command나 Control과 함께 누른 글자. 한글로 써지는 동안에는 C가 'ㅊ'으로 오므로 키의 자리로 알아낸다.
    @MainActor static func latin(_ key: KeyEquivalent) -> KeyEquivalent {
        guard !key.character.isASCII else { return key }
        return switch Int(ShellWindow.keyCode) {
        case kVK_ANSI_A: "a"
        case kVK_ANSI_C: "c"
        case kVK_ANSI_V: "v"
        case kVK_ANSI_X: "x"
        case kVK_ANSI_Z: "z"
        default: key
        }
    }
}
