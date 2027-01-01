import Core
import SwiftUI

/// 윈도우 모드의 개인 설정. 앱을 껐다 켜도 남는다.
@MainActor @Observable
final class ShellSettings {
    enum Background: String, CaseIterable, Identifiable {
        case bloom, dusk, night, plain
        var id: String { rawValue }
        var name: String {
            switch self { case .bloom: "꽃잎"; case .dusk: "노을"; case .night: "밤"; case .plain: "단색" }
        }
    }

    var background: Background { didSet { store.set(background.rawValue, forKey: "shell.background") } }
    var dark: Bool { didSet { store.set(dark, forKey: "shell.dark") } }
    var centered: Bool { didSet { store.set(centered, forKey: "shell.centered") } }
    /// Wine 창에 맥의 빨강, 노랑, 초록 단추 대신 윈도우 제목 줄을 씌운다.
    var titleBars: Bool { didSet { store.set(titleBars, forKey: "shell.titleBars") } }
    /// 하는 게임을 이 맥의 디스코드 프로필에 띄운다.
    var discord: Bool { didSet { store.set(discord, forKey: "shell.discord") } }
    /// 사용자가 만든 디스코드 애플리케이션의 ID. 비밀이 아닌 번호다. 비어 있으면 아무것도 보내지 않는다.
    var discordApp: String { didSet { store.set(discordApp, forKey: "shell.discordApp") } }
    /// 프로필에 띄우지 않을 스팀 게임의 번호. 사용자가 고르지 않은 게임은 새로 설치한 것도 모두 띄운다.
    var discordHidden: Set<String> { didSet { store.set(discordHidden.sorted(), forKey: "shell.discordHidden") } }
    /// 맥의 유튜브에서 듣는 노래를 디스코드 프로필에 띄운다. 음악이 아닌 영상은 따로 켜야 띄운다.
    var music: Bool { didSet { store.set(music, forKey: "shell.music") } }
    var musicVideos: Bool { didSet { store.set(musicVideos, forKey: "shell.musicVideos") } }
    /// scripts/youtube-script.sh가 브라우저 스크립트와 함께 만든 비밀값. 없으면 스크립트를 넣지 않은 것이다.
    var musicKey: String? { store.string(forKey: "shell.musicKey") }
    /// 화면 선명하게 키우기를 끈 스팀 게임의 번호와 실행 파일 이름
    var upscaleOff: [String: [String]] { didSet { GameGraphics.save(upscaleOff, in: store) } }
    var pinned: [String] { didSet { store.set(pinned, forKey: "shell.pinned") } }
    var recent: [String] { didSet { store.set(recent, forKey: "shell.recent") } }
    /// 작업 관리자를 열면 나올 페이지, 새로 재는 간격(초, 0이면 멈춤), 항상 위에 표시
    var tasksPage: String { didSet { store.set(tasksPage, forKey: "shell.tasksPage") } }
    var tasksSpeed: Double { didSet { store.set(tasksSpeed, forKey: "shell.tasksSpeed") } }
    var tasksOnTop: Bool { didSet { store.set(tasksOnTop, forKey: "shell.tasksOnTop") } }

    @ObservationIgnored private let store = store

    /// 작업 관리자 지킴이도 WinRunner의 설정을 쓴다.
    private static let store = Bundle.main.bundleIdentifier == ModeSignal.appID ? UserDefaults.standard : UserDefaults(suiteName: ModeSignal.appID) ?? .standard

    init() {
        background = store.string(forKey: "shell.background").flatMap(Background.init) ?? .bloom
        dark = store.bool(forKey: "shell.dark")
        centered = store.object(forKey: "shell.centered") as? Bool ?? true
        titleBars = store.object(forKey: "shell.titleBars") as? Bool ?? true
        discord = store.object(forKey: "shell.discord") as? Bool ?? true
        discordApp = store.string(forKey: "shell.discordApp") ?? ""
        discordHidden = Set(store.stringArray(forKey: "shell.discordHidden") ?? [])
        music = store.object(forKey: "shell.music") as? Bool ?? true
        musicVideos = store.bool(forKey: "shell.musicVideos")
        upscaleOff = GameGraphics.off(in: store)
        // 예전 버전에서 고정한 작업 관리자는 Wine의 것이었다.
        let current = { (key: String) in (Self.store.stringArray(forKey: key) ?? []).map { $0 == "taskmgr.exe" ? "\(BottleProgram.shell)\u{1}tasks" : $0 } }
        pinned = current("shell.pinned")
        recent = current("shell.recent")
        tasksPage = store.string(forKey: "shell.tasksPage") ?? "프로세스"
        tasksSpeed = store.object(forKey: "shell.tasksSpeed") as? Double ?? 1
        tasksOnTop = store.bool(forKey: "shell.tasksOnTop")
    }

    var theme: Theme { Theme(dark: dark) }
}

/// 윈도우 11과 비슷한 색. 크기와 색은 win11React(CC0-1.0)의 스타일을 참고했다.
struct Theme: Equatable {
    let dark: Bool
    var text: Color { dark ? .white : Color(white: 0.1) }
    var secondary: Color { dark ? .white.opacity(0.62) : .black.opacity(0.58) }
    /// 작업 표시줄과 창 바탕
    var mica: Color { dark ? Color(white: 0.125) : Color(white: 0.953) }
    var layer: Color { dark ? Color(white: 0.17) : Color(white: 0.985) }
    var hover: Color { dark ? .white.opacity(0.08) : .black.opacity(0.05) }
    var pressed: Color { dark ? .white.opacity(0.13) : .white.opacity(0.75) }
    var line: Color { dark ? .white.opacity(0.10) : .black.opacity(0.09) }
    var field: Color { dark ? .black.opacity(0.25) : .white }
    var accent: Color { dark ? Color(red: 0.30, green: 0.76, blue: 1) : Color(red: 0, green: 0.40, blue: 0.75) }
    var onAccent: Color { dark ? .black : .white }
}

/// 뒤가 흐리게 비치는 바탕
struct Acrylic: NSViewRepresentable {
    let theme: Theme
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.material = .popover
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.appearance = NSAppearance(named: theme.dark ? .darkAqua : .aqua)
    }
}
