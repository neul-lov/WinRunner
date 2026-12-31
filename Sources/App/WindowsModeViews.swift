import Core
import SwiftUI

private let korean = Locale(identifier: "ko_KR")

/// 직접 그린 배경. 그림 파일을 쓰지 않는다.
struct Wallpaper: View {
    @Environment(WindowsMode.self) private var mode: WindowsMode?
    var style: ShellSettings.Background?

    var body: some View {
        switch style ?? mode?.settings.background ?? .bloom {
        case .bloom: Canvas { Self.bloom($0, $1) }
        case .dusk: Canvas { Self.hills($0, $1, sky: [Color(red: 0.05, green: 0.09, blue: 0.22), Color(red: 0.16, green: 0.30, blue: 0.48), Color(red: 0.93, green: 0.58, blue: 0.45)], light: Color(red: 1, green: 0.86, blue: 0.68)) }
        case .night: Canvas { Self.hills($0, $1, sky: [Color(red: 0.01, green: 0.02, blue: 0.07), Color(red: 0.05, green: 0.10, blue: 0.24), Color(red: 0.13, green: 0.22, blue: 0.42)], light: Color(red: 0.90, green: 0.93, blue: 1)) }
        case .plain: Color(red: 0, green: 0.35, blue: 0.62)
        }
    }

    /// 밝은 하늘색 바탕에 파란 꽃잎이 겹겹이 펼쳐진 모양
    private static func bloom(_ context: GraphicsContext, _ size: CGSize) {
        let all = Path(CGRect(origin: .zero, size: size))
        context.fill(all, with: .linearGradient(Gradient(colors: [Color(red: 0.80, green: 0.89, blue: 0.97), Color(red: 0.62, green: 0.78, blue: 0.94)]),
                                                startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.92), reach = size.height * 0.86
        context.fill(all, with: .radialGradient(Gradient(colors: [.white.opacity(0.75), .clear]), center: center, startRadius: 0, endRadius: reach * 1.2))
        for ring in 0..<3 {
            let length = reach * (1 - 0.23 * Double(ring)), count = 9 - ring
            for i in 0..<count {
                // 바깥쪽 꽃잎부터 그려 가운데가 위에 오게 한다.
                let order = i % 2 == 0 ? i / 2 : count - 1 - i / 2
                let t = Double(order) / Double(count - 1) - 0.5
                var petal = context
                petal.translateBy(x: center.x, y: center.y)
                petal.rotate(by: .radians(t * 2.9))
                let w = length * 0.36
                var path = Path()
                path.move(to: .zero)
                path.addCurve(to: CGPoint(x: 0, y: -length), control1: CGPoint(x: -w, y: -length * 0.35), control2: CGPoint(x: -w * 0.9, y: -length * 0.95))
                path.addCurve(to: .zero, control1: CGPoint(x: w * 0.55, y: -length * 0.85), control2: CGPoint(x: w * 0.75, y: -length * 0.3))
                let shade = 0.10 * Double(ring) + 0.12 * abs(t)
                petal.addFilter(.shadow(color: Color(red: 0, green: 0.10, blue: 0.40).opacity(0.35), radius: size.height * 0.018))
                petal.fill(path, with: .linearGradient(
                    Gradient(colors: [Color(red: 0.02, green: 0.16 + shade, blue: 0.62 + shade), Color(red: 0.05, green: 0.42 + shade, blue: 0.93), Color(red: 0.45, green: 0.76, blue: 1)]),
                    startPoint: CGPoint(x: w * 0.4, y: 0), endPoint: CGPoint(x: -w * 0.4, y: -length)))
            }
        }
    }

    private static func hills(_ context: GraphicsContext, _ size: CGSize, sky: [Color], light: Color) {
        context.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: sky), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.85)))
        context.fill(Path(ellipseIn: CGRect(x: size.width * 0.68, y: size.height * 0.46, width: size.height * 0.16, height: size.height * 0.16)), with: .color(light))
        let hills: [(Double, Double, Double, Color)] = [
            (0.62, 0.050, 0.4, Color(red: 0.36, green: 0.33, blue: 0.50)),
            (0.71, 0.060, 2.1, Color(red: 0.20, green: 0.24, blue: 0.42)),
            (0.81, 0.045, 4.0, Color(red: 0.10, green: 0.15, blue: 0.30)),
        ]
        for (base, height, phase, color) in hills {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height))
            for step in 0...80 {
                let t = Double(step) / 80
                let wave = sin(t * 5 + phase) + 0.4 * sin(t * 11 + phase * 2)
                path.addLine(to: CGPoint(x: size.width * t, y: size.height * (base - height * wave)))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            context.fill(path, with: .color(color))
        }
    }
}

struct LockView: View {
    @Environment(WindowsMode.self) private var mode

    var body: some View {
        ZStack {
            Wallpaper()
            LinearGradient(colors: [.black.opacity(0.25), .clear, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 2) {
                Text(mode.now, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    .font(.system(size: 112, weight: .semibold))
                    .environment(\.locale, Locale(identifier: "ko_KR@hours=h23"))
                Text(mode.now, format: .dateTime.month(.wide).day().weekday(.wide).locale(korean))
                    .font(.system(size: 26, weight: .medium))
                Spacer()
                Text("클릭하거나 아무 키나 누르세요. 왼쪽으로 쓸어넘기거나 Esc를 누르면 맥으로 돌아갑니다.").font(.system(size: 14)).opacity(0.9)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 8)
            .padding(.vertical, 100)
            HStack(spacing: 14) { StatusIcons() }
                .font(.system(size: 17)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(28)
        }
    }
}

struct StatusIcons: View {
    @Environment(WindowsMode.self) private var mode

    var body: some View {
        let status = mode.status
        Image(systemName: status.online ? "wifi" : "wifi.slash")
        Image(systemName: status.muted || status.volume == 0 ? "speaker.slash" : "speaker.wave.2")
        if let battery = status.battery {
            Image(systemName: status.charging ? "battery.100percent.bolt" : battery > 85 ? "battery.100percent" : battery > 60 ? "battery.75percent"
                : battery > 35 ? "battery.50percent" : battery > 10 ? "battery.25percent" : "battery.0percent")
        }
    }
}

/// 창 위에 잠깐 뜨는 글
struct ToastView: View {
    let text: String

    /// 짧은 글은 그 길이에 맞추고, 긴 글은 줄을 바꾼다.
    private var width: CGFloat {
        let size = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 13)])
            .boundingRect(with: NSSize(width: 380, height: 10_000), options: [.usesLineFragmentOrigin])
        return min(380, size.width.rounded(.up) + 2)
    }

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(.white)
            .lineLimit(12)
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(white: 0.12).opacity(0.94), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.16)) }
    }
}

// MARK: 바탕화면

struct DesktopView: View {
    @Environment(WindowsMode.self) private var mode
    let topInset: CGFloat
    let bottomInset: CGFloat
    @State private var selection: String?
    @State private var renaming: String?
    @State private var items: [BottleFiles.Item] = []
    @State private var hasSteam = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            Wallpaper()
                .contentShape(.rect)
                .onTapGesture {
                    selection = nil
                    mode.desktopClicked()
                }
                .contextMenu { menu }
            if let files = mode.files {
                LazyHGrid(rows: [GridItem(.adaptive(minimum: 98), spacing: 4)], spacing: 4) {
                    VStack(spacing: 5) {
                        Image(systemName: "desktopcomputer").resizable().scaledToFit().foregroundStyle(.white).padding(4).frame(width: 44, height: 44)
                        Text("내 PC").font(.system(size: 12)).foregroundStyle(.white)
                    }
                    .modifier(DesktopShadow())
                    .padding(.top, 8)
                    .frame(width: 92, height: 96, alignment: .top)
                    .background(selection == "pc" ? .white.opacity(0.24) : .black.opacity(0.001), in: .rect(cornerRadius: 4))
                    .contentShape(.rect)
                    .modifier(FileClick(open: { mode.openExplorer() }) { selection = "pc" })
                    ForEach(programs) { program in
                        VStack(spacing: 5) {
                            ProgramIcon(program: program, size: 44)
                            Text(program.name).font(.system(size: 12)).foregroundStyle(.white)
                        }
                        .modifier(DesktopShadow())
                        .padding(.top, 8)
                        .frame(width: 92, height: 96, alignment: .top)
                        .background(selection == program.id ? .white.opacity(0.24) : .black.opacity(0.001), in: .rect(cornerRadius: 4))
                        .contentShape(.rect)
                        .modifier(FileClick(open: { mode.run(program) }) { selection = program.id })
                    }
                    ForEach(items) { item in
                        FileCell(item: item, files: files, isSelected: selection == item.id, renaming: $renaming, asList: false, theme: Theme(dark: true), onDesktop: true)
                            .frame(width: 92)
                            .modifier(FileClick(open: { mode.open(item.url) }) { selection = item.id })
                            // 바탕화면은 키보드를 받지 않으므로 이름은 탐색기에서 바꾼다.
                            .contextMenu { FileMenu(urls: [item.url], open: { mode.open(item.url) }, rename: { mode.openExplorer(files.userFolder("Desktop")) }) }
                    }
                }
                .padding(.top, topInset + 8)
                .padding(.leading, 8)
                .padding(.bottom, bottomInset + 8)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .onChange(of: mode.filesVersion, initial: true) { reload() }
        .onChange(of: mode.windows.count) { reload() }
        .onChange(of: mode.focused) { reload() }
    }

    /// 처음부터 있는 바탕화면 아이콘
    private var programs: [BottleProgram] {
        BottleProgram.builtIn.filter { $0.kind == .browser } + (hasSteam ? [] : [.steamInstall])
    }

    private func reload() {
        guard let files = mode.files else { return }
        hasSteam = mode.runner.map { SteamInstall.isInstalled(in: $0.bottle) } ?? true
        let found = files.users.flatMap { (try? files.list(files.drive.appending(path: "users/\($0)/Desktop"))) ?? [] }
        if found != items { items = found }
    }

    @ViewBuilder private var menu: some View {
        if let files = mode.files {
            let folder = files.userFolder("Desktop")
            Button("새 폴더") { mode.attempt { try files.create(folder: true, named: "새 폴더", in: folder) } }
            Button("새 텍스트 문서") { mode.attempt { try files.create(folder: false, named: "새 텍스트 문서.txt", in: folder) } }
            Button("붙여넣기") { mode.paste(into: folder) }.disabled(mode.clipboard == nil)
            if !mode.trashed.isEmpty { Button("지우기 취소") { mode.untrash() } }
            Divider()
            Button("맥에서 파일 가져오기…") { mode.importFromMac(into: folder) }
            Button("새로 고침") { mode.filesChanged() }
            Divider()
            Button("개인 설정") { mode.openShell(.settings) }
        }
    }
}

// MARK: 작업 표시줄

struct TaskbarView: View {
    @Environment(WindowsMode.self) private var mode

    private struct Entry: Identifiable {
        let id: String
        let program: BottleProgram?
        let windows: [TaskWindow]
    }

    /// 고정한 프로그램 먼저, 그다음 열려 있는 나머지
    private var entries: [Entry] {
        var open = Dictionary(grouping: mode.taskWindows, by: \.app)
        let order = mode.taskWindows.map(\.app)
        let all = BottleProgram.builtIn + mode.catalog.installed
        let fixed = all.filter { $0.staysOnTaskbar || mode.settings.pinned.contains($0.id) }
        var result = fixed.map { program in
            // 스팀처럼 한 프로그램의 창을 여러 실행 파일이 띄우기도 한다.
            let apps = order.filter { program.command == BottleProgram.shell ? $0 == program.arguments.first : program.owns(executable: $0) }
            return Entry(id: program.id, program: program, windows: apps.flatMap { open.removeValue(forKey: $0) ?? [] })
        }
        var seen = Set<String>()
        for app in order where seen.insert(app).inserted {
            if let windows = open[app] { result.append(Entry(id: app, program: nil, windows: windows)) }
        }
        return result
    }

    var body: some View {
        let theme = mode.settings.theme
        ZStack {
            HStack(spacing: 4) {
                TaskbarButton(theme: theme, isActive: mode.flyout == .start, help: "시작") { mode.toggle(.start) } label: { StartLogo(size: 24) }
                    .contextMenu { startMenu }
                ForEach(entries) { entry in button(entry, theme) }
            }
            .frame(maxWidth: .infinity, alignment: mode.settings.centered ? .center : .leading)
            .padding(.leading, mode.settings.centered ? 340 : 10)
            .padding(.trailing, 340)
            HStack(spacing: 4) {
                Spacer()
                if !mode.tray.isEmpty {
                    TaskbarButton(theme: theme, isActive: mode.flyout == .tray, help: "숨겨진 프로그램 표시") { mode.toggle(.tray) } label: {
                        Image(systemName: "chevron.up").font(.system(size: 12, weight: .semibold))
                    }
                }
                TaskbarButton(theme: theme, isActive: false, help: "맥으로 돌아가기(Control+Option+M)") { mode.leave() } label: {
                    Label("맥으로", systemImage: "arrow.uturn.backward").font(.system(size: 12)).padding(.horizontal, 4)
                }
                if let letter = mode.status.inputLetter {
                    Text(letter)
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 30, height: 40)
                        .help(letter == "한" ? "지금 한글로 써집니다" : letter == "A" ? "지금 영어로 써집니다" : "지금 입력 언어")
                        .accessibilityLabel(letter == "한" ? "한글 입력" : letter == "A" ? "영어 입력" : letter)
                }
                TaskbarButton(theme: theme, isActive: mode.flyout == .quick, help: "빠른 설정") { mode.toggle(.quick) } label: {
                    HStack(spacing: 8) { StatusIcons() }.font(.system(size: 13)).padding(.horizontal, 4)
                }
                TaskbarButton(theme: theme, isActive: mode.flyout == .calendar, help: "달력") { mode.toggle(.calendar) } label: {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(mode.now, format: .dateTime.hour().minute().locale(korean))
                        Text(mode.now, format: .iso8601.year().month().day())
                    }
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .padding(.horizontal, 2)
                }
                Button { mode.showDesktop() } label: {
                    Rectangle().fill(.black.opacity(0.001)).frame(width: 12)
                        .overlay(alignment: .center) { Rectangle().fill(theme.line).frame(width: 1, height: 18) }
                }
                .buttonStyle(.plain)
                .help("바탕화면 보기")
            }
        }
        .foregroundStyle(theme.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { theme.mica.opacity(0.82).background(Acrylic(theme: theme)) }
        .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
        .contentShape(.rect)
        .contextMenu {
            Button("작업 관리자") { mode.openTasks() }
            Button("작업 표시줄 설정") { mode.openShell(.settings) }
        }
        .environment(\.colorScheme, theme.dark ? .dark : .light)
    }

    @ViewBuilder private func button(_ entry: Entry, _ theme: Theme) -> some View {
        let isFront = entry.windows.contains { $0.id == mode.focused }
        let title = entry.windows.count == 1 ? entry.windows[0].title : entry.program?.name ?? entry.windows.first?.title ?? ""
        TaskbarButton(theme: theme, isActive: isFront, windowCount: entry.windows.count, help: title,
                      hover: { x, inside in mode.hover(entry.windows, x: x, inside: inside) }) {
            if entry.windows.isEmpty, let program = entry.program { mode.run(program) }
            else if entry.windows.count == 1 { mode.toggle(entry.windows[0]) }
            // 여러 창이면 누를 때마다 다음 창으로 넘어간다.
            else if let now = entry.windows.firstIndex(where: { $0.id == mode.focused }) { mode.bring(entry.windows[(now + 1) % entry.windows.count]) }
            else if let last = entry.windows.last { mode.bring(last) }
        } label: {
            if let program = entry.program { ProgramIcon(program: program, size: 26) }
            else if case .shell(let window)? = entry.windows.first { ProgramIcon(kind: window.kind.icon, size: 26) }
            else if case .wine(let window)? = entry.windows.first { WindowIcon(executable: window.executable, size: 26) }
        }
        .contextMenu {
            ForEach(entry.windows) { window in Button(window.title) { mode.bring(window) } }
            if let program = entry.program {
                if !entry.windows.isEmpty { Divider(); Button("새 창") { mode.run(program) } }
                if !program.staysOnTaskbar { Button("작업 표시줄에서 제거") { mode.settings.pinned.removeAll { $0 == program.id } } }
            }
            if !entry.windows.isEmpty {
                Divider()
                Button(entry.windows.count == 1 ? "창 닫기" : "모든 창 닫기") { entry.windows.forEach(mode.close) }
                if case .wine(let window)? = entry.windows.first {
                    Button("강제로 끝내기(저장 안 한 내용은 사라짐)") { mode.kill(window.executable) }
                }
            }
        }
    }

    @ViewBuilder private var startMenu: some View {
        ForEach(BottleProgram.builtIn.filter { [.browser, .files, .settings, .tasks, .terminal].contains($0.kind) }) { program in
            Button(program.name) { mode.run(program) }
        }
        Button("실행") { mode.openShell(.run) }
        Divider()
        Button("바탕화면 보기") { mode.showDesktop() }
        Button("잠금") { mode.showLock() }
        Button("윈도우 관리(맥 화면)") { mode.openManager() }
        Button("맥으로 돌아가기") { mode.leave() }
    }
}

/// 시작 단추. Microsoft 로고가 아니라 둥근 잎 네 장
struct StartLogo: View {
    let size: CGFloat
    var body: some View {
        let half = size * 0.46, round = half * 0.62, small = half * 0.16
        VStack(spacing: size * 0.08) {
            HStack(spacing: size * 0.08) {
                UnevenRoundedRectangle(topLeadingRadius: round, bottomLeadingRadius: small, bottomTrailingRadius: small, topTrailingRadius: small).frame(width: half, height: half)
                UnevenRoundedRectangle(topLeadingRadius: small, bottomLeadingRadius: small, bottomTrailingRadius: small, topTrailingRadius: round).frame(width: half, height: half)
            }
            HStack(spacing: size * 0.08) {
                UnevenRoundedRectangle(topLeadingRadius: small, bottomLeadingRadius: round, bottomTrailingRadius: small, topTrailingRadius: small).frame(width: half, height: half)
                UnevenRoundedRectangle(topLeadingRadius: small, bottomLeadingRadius: small, bottomTrailingRadius: round, topTrailingRadius: small).frame(width: half, height: half)
            }
        }
        .foregroundStyle(.linearGradient(colors: [Color(red: 0.25, green: 0.72, blue: 1), Color(red: 0, green: 0.36, blue: 0.80)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

private struct TaskbarButton<Label: View>: View {
    let theme: Theme
    let isActive: Bool
    var windowCount = 0
    let help: String
    /// 단추의 가운데 자리와, 마우스가 들어왔는지
    var hover: ((CGFloat, Bool) -> Void)?
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovering = false
    @State private var middle: CGFloat = 0

    var body: some View {
        Button(action: action) {
            label
                .padding(.horizontal, 6)
                .frame(minWidth: 40)
                .frame(height: 40)
                .background(isActive ? theme.pressed : hovering ? theme.hover : .black.opacity(0.001), in: .rect(cornerRadius: 4))
                .overlay(alignment: .bottom) {
                    if windowCount > 0 {
                        HStack(spacing: 2) {
                            Capsule().fill(isActive ? theme.accent : theme.secondary).frame(width: isActive ? 16 : 6, height: 3)
                            if windowCount > 1 { Capsule().fill(theme.secondary).frame(width: 4, height: 3) }
                        }
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midX } action: { middle = $0 }
        .onHover {
            hovering = $0
            hover?(middle, $0)
        }
        .help(windowCount > 0 ? "" : help) // 창이 있으면 미리보기가 제목까지 보여 준다.
        .accessibilityLabel(help)
    }
}

/// 작업 표시줄의 단추 위에 나오는 창 그림. 누르면 그 창으로 가고, X를 누르면 닫는다.
struct PeekView: View {
    @Environment(WindowsMode.self) private var mode

    var body: some View {
        let theme = mode.settings.theme
        VStack(spacing: SwitcherLayout.spacing) {
            if let (items, layout) = mode.peek {
                ForEach(layout.rows, id: \.lowerBound) { row in
                    HStack(spacing: SwitcherLayout.spacing) {
                        ForEach(row, id: \.self) { index in
                            SwitcherCard(window: items[index], size: layout.sizes[index], isSelected: false, theme: theme) { mode.close(items[index]) }
                                .onTapGesture {
                                    mode.closePeek()
                                    mode.bring(items[index])
                                }
                                .id(items[index].id)
                        }
                    }
                }
            }
        }
        .modifier(FlyoutBackground(theme: theme))
        .onHover { mode.hoverPeek(inside: $0) }
    }
}

// MARK: 작업 표시줄에서 펼쳐지는 창

private struct FlyoutBackground: ViewModifier {
    let theme: Theme
    func body(content: Content) -> some View {
        content
            .foregroundStyle(theme.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { theme.mica.opacity(0.88).background(Acrylic(theme: theme)) }
            .clipShape(.rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line) }
            .environment(\.colorScheme, theme.dark ? .dark : .light)
    }
}

/// 창을 숨기고 뒤에서 도는 프로그램. 진짜 윈도우의 '숨겨진 아이콘 표시'와 같고, 알아보기 쉽게 이름도 보인다.
struct TrayView: View {
    @Environment(WindowsMode.self) private var mode
    private static let row: CGFloat = 40

    /// 창이 작업 표시줄 위로 길어지지 않게 여덟 개까지만 한 번에 보인다.
    static func size(count: Int) -> NSSize { NSSize(width: 270, height: row * CGFloat(max(1, min(8, count))) + 16) }

    var body: some View {
        let theme = mode.settings.theme
        ScrollView {
            VStack(spacing: 0) {
                ForEach(mode.tray) { icon in Row(icon: icon, theme: theme).frame(height: Self.row) }
            }
            .padding(8)
        }
        .scrollIndicators(.never)
        .modifier(FlyoutBackground(theme: theme))
    }

    private struct Row: View {
        @Environment(WindowsMode.self) private var mode
        let icon: TrayIcon
        let theme: Theme
        @State private var hovering = false

        var body: some View {
            HStack(spacing: 10) {
                if let image = mode.trayImages[icon.id] { Image(nsImage: image).resizable().interpolation(.high).frame(width: 20, height: 20) }
                else { WindowIcon(executable: icon.executable, size: 20) }
                Text(icon.name).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(hovering ? theme.hover : .clear, in: .rect(cornerRadius: 4))
            .overlay { TrayClicks { right, clicks, mouse in mode.press(icon, right: right, clicks: clicks, at: mouse) } }
            .onHover { hovering = $0 }
            .accessibilityElement()
            .accessibilityLabel(icon.name)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { mode.press(icon, right: false, clicks: 2, at: NSEvent.mouseLocation) }
        }
    }
}

/// 왼쪽과 오른쪽 단추, 두 번 누르기를 가려 받는다.
private struct TrayClicks: NSViewRepresentable {
    let action: (Bool, Int, NSPoint) -> Void

    final class Pad: NSView {
        var action: (Bool, Int, NSPoint) -> Void = { _, _, _ in }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func rightMouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { send(event, right: event.modifierFlags.contains(.control)) }
        override func rightMouseUp(with event: NSEvent) { send(event, right: true) }
        private func send(_ event: NSEvent, right: Bool) {
            guard let window, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            action(right, right ? 1 : max(1, min(2, event.clickCount)), window.convertPoint(toScreen: event.locationInWindow))
        }
    }

    func makeNSView(context: Context) -> Pad { Pad() }
    func updateNSView(_ pad: Pad, context: Context) { pad.action = action }
}

/// 윈도우를 끄는 동안의 화면. 앱이 닫히기를 기다릴 때는 작은 카드, 마지막에는 화면 전체다.
struct ShutdownView: View {
    static let card = NSSize(width: 420, height: 240)
    @Environment(WindowsMode.self) private var mode

    var body: some View {
        if case .closing(let names) = mode.shutdown {
            let theme = mode.settings.theme
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(names.isEmpty ? "앱을 닫는 중…" : "이 앱이 아직 닫히지 않았습니다").font(.system(size: 14, weight: .semibold))
                }
                ForEach(Array(names.prefix(3).enumerated()), id: \.offset) { Text("· " + $1).font(.system(size: 12)).lineLimit(1) }
                if names.count > 3 { Text("외 \(names.count - 3)개").font(.system(size: 12)) }
                Text(names.isEmpty ? "다 닫히면 스팀까지 끄고 종료합니다." : "저장할지 물으면 답해 주세요. 그냥 종료하면 저장하지 않은 내용은 사라집니다.")
                    .font(.system(size: 12)).foregroundStyle(theme.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("취소") { mode.cancelShutdown() }
                    Button("그냥 종료") { mode.forceShutdown() }
                }
            }
            .padding(16)
            .modifier(FlyoutBackground(theme: theme))
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: Self.card.width, height: Self.card.height, alignment: .bottom)
        } else {
            ZStack {
                Color(red: 0, green: 0.30, blue: 0.58)
                VStack(spacing: 22) {
                    ProgressView().controlSize(.large)
                    Text("종료하는 중").font(.system(size: 24))
                }
                .foregroundStyle(.white)
                .environment(\.colorScheme, .dark)
            }
        }
    }
}

struct StartMenuView: View {
    @Environment(WindowsMode.self) private var mode
    @State private var query = ""
    @State private var showAll = false
    @State private var showPower = false
    @State private var files: [BottleFiles.Item] = []
    @State private var pick = 0
    @FocusState private var searching: Bool

    /// 검색 결과 하나
    private enum Found: Identifiable {
        case app(BottleProgram), file(BottleFiles.Item), web(URL)
        var id: String { switch self { case .app(let p): "a" + p.id; case .file(let f): "f" + f.id; case .web: "w" } }
        var group: String { switch self { case .app: "앱"; case .file: "파일"; case .web: "인터넷" } }
    }

    private var all: [BottleProgram] {
        (mode.catalog.installed + BottleProgram.builtIn).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let theme = mode.settings.theme
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(theme.secondary)
                TextField("앱, 파일, 인터넷 검색", text: $query).textFieldStyle(.plain).focused($searching)
                    .onSubmit { let all = results; if all.indices.contains(pick) { open(all[pick]) } }
                    .onKeyPress(phases: [.down, .repeat]) { press in
                        guard !query.isEmpty, press.key == .downArrow || press.key == .upArrow else { return .ignored }
                        pick = max(0, min(results.count - 1, pick + (press.key == .downArrow ? 1 : -1)))
                        return .handled
                    }
                    .onChange(of: query) { pick = 0 }
                    .task(id: query) {
                        let text = query.trimmingCharacters(in: .whitespaces)
                        guard !text.isEmpty, let drive = mode.files else { files = []; return }
                        try? await Task.sleep(for: .milliseconds(120)) // 글자를 이어서 치는 동안에는 찾지 않는다.
                        guard !Task.isCancelled else { return }
                        let search = Task.detached { drive.find(text, limit: 8) }
                        let found = await withTaskCancellationHandler { await search.value } onCancel: { search.cancel() }
                        if !Task.isCancelled { files = found }
                    }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(theme.field, in: .capsule)
            .overlay { Capsule().strokeBorder(theme.line) }
            .padding(.horizontal, 32)
            .padding(.top, 28)
            .padding(.bottom, 20)

            ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !query.isEmpty {
                        let all = results
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(all.enumerated()), id: \.element.id) { index, found in
                                if index == 0 || all[index - 1].group != found.group {
                                    Text(found.group).font(.system(size: 14, weight: .semibold)).padding(.top, index == 0 ? 0 : 12).padding(.bottom, 4)
                                }
                                result(found, isPicked: index == pick, theme)
                            }
                        }
                    } else if showAll {
                        header("모두", "뒤로", theme) { showAll = false }
                        rows(all, theme)
                    } else {
                        header("고정됨", "모두", theme) { showAll = true }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 6), spacing: 4) {
                            ForEach(mode.catalog.installed + BottleProgram.builtIn) { program in
                                Tile(theme: theme) { mode.run(program) } label: {
                                    VStack(spacing: 8) {
                                        ProgramIcon(program: program, size: 34)
                                        Text(program.name).font(.system(size: 12)).lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 84)
                                }
                                .contextMenu { pin(program) }
                            }
                        }
                        let recent = mode.settings.recent.compactMap { id in all.first { $0.id == id } }
                        if !recent.isEmpty {
                            Text("최근에 연 앱").font(.system(size: 14, weight: .semibold)).padding(.top, 14)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                                ForEach(recent) { program in row(program, theme) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: pick) { let all = results; if all.indices.contains(pick) { reader.scrollTo(all[pick].id) } }
            }

            HStack {
                Text(NSFullUserName().prefix(1)).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.onAccent)
                    .frame(width: 30, height: 30).background(theme.accent, in: .circle)
                Text(NSFullUserName()).font(.system(size: 12))
                Spacer()
                if showPower {
                    Button("잠금") { mode.showLock() }
                    Button("맥으로 돌아가기") { mode.leave() }.help("게임과 프로그램은 켜 둔 채 맥 화면으로 갑니다.")
                    Button("시스템 종료") { mode.shutDownWindows() }.help("게임, 스팀, 뒤에서 도는 것까지 모두 끕니다.")
                }
                ToolButton("power", "전원") { showPower.toggle() }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 32)
            .frame(height: 64)
            .background(theme.hover)
        }
        .modifier(FlyoutBackground(theme: theme))
        .onChange(of: mode.flyout == .start, initial: true) { _, open in
            query = ""
            showAll = false
            showPower = false
            searching = open
        }
    }

    private var results: [Found] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        // 이름이 그 말로 시작하는 앱이 먼저 나온다.
        let apps = all.filter { $0.matches(text) }, first = apps.filter { $0.name.lowercased().hasPrefix(text.lowercased()) }
        return (first + apps.filter { !first.contains($0) }).map(Found.app) + files.map(Found.file) + (WebAddress.search(for: text).map { [.web($0)] } ?? [])
    }

    private func open(_ found: Found) {
        switch found {
        case .app(let program): mode.run(program)
        case .file(let item):
            mode.closeFlyout()
            mode.open(item.url)
        case .web(let url):
            let model = BrowserModel(mode: mode)
            model.load(url)
            mode.openShell(.browser(model))
        }
    }

    @ViewBuilder private func result(_ found: Found, isPicked: Bool, _ theme: Theme) -> some View {
        Tile(theme: theme) { open(found) } label: {
            HStack(spacing: 12) {
                switch found {
                case .app(let program):
                    ProgramIcon(program: program, size: 26)
                    Text(program.name)
                case .file(let item):
                    if let files = mode.files {
                        FileIcon(item: item, files: files, size: 26, color: theme.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name)
                            Text(ExplorerModel.name(of: item.url.deletingLastPathComponent())).font(.system(size: 11)).foregroundStyle(theme.secondary)
                        }
                    }
                case .web:
                    ProgramIcon(kind: .browser, size: 26)
                    Text("인터넷에서 '\(query)' 찾기")
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(isPicked ? theme.pressed : .clear, in: .rect(cornerRadius: 4))
        }
        .contextMenu {
            switch found {
            case .app(let program): pin(program)
            case .file(let item): Button("파일 위치 열기") { mode.openExplorer(item.url.deletingLastPathComponent()) }
            case .web: EmptyView()
            }
        }
    }

    private func header(_ title: String, _ button: String, _ theme: Theme, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title).font(.system(size: 14, weight: .semibold))
            Spacer()
            Button(button, action: action).font(.system(size: 12))
        }
    }

    private func rows(_ programs: [BottleProgram], _ theme: Theme) -> some View {
        LazyVStack(spacing: 2) { ForEach(programs) { row($0, theme) } }
    }

    private func row(_ program: BottleProgram, _ theme: Theme) -> some View {
        Tile(theme: theme) { mode.run(program) } label: {
            HStack(spacing: 12) {
                ProgramIcon(program: program, size: 26)
                Text(program.name).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 42)
        }
        .contextMenu { pin(program) }
    }

    @ViewBuilder private func pin(_ program: BottleProgram) -> some View {
        if !program.staysOnTaskbar {
            if mode.settings.pinned.contains(program.id) {
                Button("작업 표시줄에서 제거") { mode.settings.pinned.removeAll { $0 == program.id } }
            } else { Button("작업 표시줄에 고정") { mode.settings.pinned.append(program.id) } }
        }
        if program.kind == .installed {
            if let file = program.target.flatMap({ mode.files?.file(at: $0) }) { Button("파일 위치 열기") { mode.openExplorer(file.deletingLastPathComponent()) } }
            Button("프로그램 제거") { mode.run(BottleProgram(name: "프로그램 제거", kind: .control, command: "uninstaller.exe", arguments: [])) }
        }
    }
}

private struct Tile<Label: View>: View {
    let theme: Theme
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label.background(hovering ? theme.pressed : .black.opacity(0.001), in: .rect(cornerRadius: 4)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct QuickSettingsView: View {
    @Environment(WindowsMode.self) private var mode

    var body: some View {
        let theme = mode.settings.theme, status = mode.status
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                tile(status.online ? "wifi" : "wifi.slash", status.online ? "인터넷 연결됨" : "연결 안 됨", on: status.online, theme) {}
                    .allowsHitTesting(false)
                tile("moon.fill", "어두운 모드", on: mode.settings.dark, theme) { mode.settings.dark.toggle() }
                tile("arrow.uturn.backward", "맥으로", on: false, theme) { mode.leave() }
            }
            HStack(spacing: 12) {
                ToolButton(status.muted ? "speaker.slash" : "speaker.wave.2", status.muted ? "소리 켜기" : "음소거", enabled: status.volume != nil) { status.toggleMute() }
                if let volume = status.volume {
                    Slider(value: Binding(get: { Double(volume) }, set: { status.setVolume(Float($0)) }), in: 0...1).tint(theme.accent)
                    Text("\(Int((volume * 100).rounded()))").font(.system(size: 12)).monospacedDigit().frame(width: 28, alignment: .trailing)
                } else {
                    Text("이 출력 장치는 여기서 소리를 조절할 수 없습니다.").font(.system(size: 12)).foregroundStyle(theme.secondary)
                }
            }
            Spacer(minLength: 0)
            Rectangle().fill(theme.line).frame(height: 1)
            HStack {
                if let battery = status.battery {
                    Label("\(battery)%" + (status.charging ? " (전원 연결됨)" : ""), systemImage: "battery.100percent").font(.system(size: 12))
                }
                Spacer()
                ToolButton("gearshape", "설정") { mode.openShell(.settings) }
            }
        }
        .padding(22)
        .modifier(FlyoutBackground(theme: theme))
    }

    private func tile(_ symbol: String, _ name: String, on: Bool, _ theme: Theme, action: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Button(action: action) {
                Image(systemName: symbol).font(.system(size: 16))
                    .foregroundStyle(on ? theme.onAccent : theme.text)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(on ? theme.accent : theme.field, in: .rect(cornerRadius: 5))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(theme.line) }
            }
            .buttonStyle(.plain)
            Text(name).font(.system(size: 11)).lineLimit(1)
        }
    }
}

struct CalendarView: View {
    @Environment(WindowsMode.self) private var mode
    @State private var offset = 0

    var body: some View {
        let theme = mode.settings.theme, calendar = Calendar(identifier: .gregorian)
        let month = calendar.date(byAdding: .month, value: offset, to: calendar.dateInterval(of: .month, for: mode.now)!.start)!
        let first = calendar.date(byAdding: .day, value: 1 - calendar.component(.weekday, from: month), to: month)!
        VStack(alignment: .leading, spacing: 14) {
            Text(mode.now, format: .dateTime.month(.wide).day().weekday(.wide).locale(korean)).font(.system(size: 14, weight: .semibold))
            Rectangle().fill(theme.line).frame(height: 1)
            HStack {
                Text(month, format: .dateTime.year().month(.wide).locale(korean)).font(.system(size: 13, weight: .semibold))
                Spacer()
                ToolButton("chevron.up", "이전 달") { offset -= 1 }
                ToolButton("chevron.down", "다음 달") { offset += 1 }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                ForEach(["일", "월", "화", "수", "목", "금", "토"], id: \.self) { Text($0).font(.system(size: 12, weight: .semibold)).frame(height: 26) }
                ForEach(0..<42, id: \.self) { i in
                    let day = calendar.date(byAdding: .day, value: i, to: first)!
                    let today = calendar.isDate(day, inSameDayAs: mode.now)
                    Text("\(calendar.component(.day, from: day))")
                        .font(.system(size: 12))
                        .foregroundStyle(today ? theme.onAccent : calendar.isDate(day, equalTo: month, toGranularity: .month) ? theme.text : theme.secondary)
                        .frame(width: 32, height: 32)
                        .background(today ? theme.accent : .clear, in: .circle)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .modifier(FlyoutBackground(theme: theme))
        .onChange(of: mode.flyout == .calendar) { offset = 0 }
    }
}

/// 윈도우 11의 Alt+Tab처럼 창마다 아이콘, 제목, 창 그림을 보여 준다.
struct SwitcherView: View {
    @Environment(WindowsMode.self) private var mode

    var body: some View {
        let theme = mode.settings.theme
        VStack(spacing: SwitcherLayout.spacing) {
            if let (items, selected, layout) = mode.switcher {
                ForEach(layout.rows, id: \.lowerBound) { row in
                    HStack(spacing: SwitcherLayout.spacing) {
                        ForEach(row, id: \.self) { index in
                            SwitcherCard(window: items[index], size: layout.sizes[index], isSelected: index == selected, theme: theme) { mode.closeInSwitcher(at: index) }
                                .onTapGesture { mode.finishSwitcher(at: index) }
                                .id(items[index].id)
                        }
                    }
                }
            }
        }
        .modifier(FlyoutBackground(theme: theme))
        .contentShape(.rect)
        .onTapGesture { mode.closeSwitcher() }
    }
}

private struct SwitcherCard: View {
    @Environment(WindowsMode.self) private var mode
    let window: TaskWindow
    let size: CGSize
    let isSelected: Bool
    let theme: Theme
    let close: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                icon(window, 16)
                Text(window.title).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            .padding(.trailing, hovering || isSelected ? 40 : 10)
            .frame(width: size.width, height: SwitcherLayout.title)
            .overlay(alignment: .trailing) {
                // 마우스를 올린 카드와 고른 카드에만 나온다.
                if hovering || isSelected { CaptionButton(symbol: "xmark", help: "닫기", theme: theme, focused: true, isClose: true, width: 36, action: close) }
            }
            ZStack {
                if let image = mode.previews[window.id] {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                } else {
                    icon(window, 48)
                }
            }
            .frame(width: size.width, height: size.height)
            .background(theme.hover)
        }
        .background(theme.layer)
        .clipShape(.rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line) }
        .overlay { if isSelected { RoundedRectangle(cornerRadius: 12).strokeBorder(theme.accent, lineWidth: 3).padding(-6) } }
        .contentShape(.rect)
        .onHover { hovering = $0 }
    }

    @ViewBuilder private func icon(_ window: TaskWindow, _ size: CGFloat) -> some View {
        switch window {
        case .wine(let w): WindowIcon(executable: w.executable, size: size)
        case .shell(let w): ProgramIcon(kind: w.kind.icon, size: size)
        }
    }
}

// MARK: 아이콘

struct ProgramIcon: View {
    @Environment(WindowsMode.self) private var mode
    let kind: BottleProgram.Kind
    var path: String?
    var index = 0
    let size: CGFloat

    init(kind: BottleProgram.Kind, size: CGFloat) {
        self.kind = kind
        self.size = size
    }

    init(program: BottleProgram, size: CGFloat) {
        kind = program.kind
        path = program.iconPath
        index = program.iconIndex
        self.size = size
    }

    var body: some View {
        if let path, let image = mode.icons[WindowsMode.iconKey(path, index)] {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            drawn
                // 도우미가 준비되기 전에 나온 아이콘은 filesVersion이 바뀔 때 다시 요청한다.
                .task(id: "\(path ?? "")|\(index)|\(mode.filesVersion)") { if let path { mode.requestIcon(path, index) } }
        }
    }

    @ViewBuilder private var drawn: some View {
        if kind == .files {
            Image(systemName: "folder.fill").resizable().scaledToFit()
                .foregroundStyle(.linearGradient(colors: [Color(red: 1, green: 0.85, blue: 0.42), Color(red: 0.96, green: 0.69, blue: 0.18)], startPoint: .top, endPoint: .bottom))
                .frame(width: size, height: size)
        } else {
            let (symbol, color): (String, Color) = switch kind {
            case .notepad: ("note.text", Color(red: 0.20, green: 0.60, blue: 0.90))
            case .wordpad: ("doc.richtext", .indigo)
            case .minesweeper: ("flag.fill", .red)
            case .tasks: ("waveform.path.ecg", .teal)
            case .control: ("slider.horizontal.3", Color(red: 0.20, green: 0.45, blue: 0.80))
            case .settings: ("gearshape.fill", .gray)
            case .terminal: ("terminal.fill", Color(white: 0.2))
            case .browser: ("globe", Color(red: 0.05, green: 0.48, blue: 0.85))
            case .steam: ("arrow.down.circle.fill", Color(red: 0.10, green: 0.22, blue: 0.36))
            case .viewer: ("photo.fill", Color(red: 0.18, green: 0.50, blue: 0.86))
            case .registry: ("square.stack.3d.up.fill", .cyan)
            case .installed, .files: ("app.fill", Color(red: 0.45, green: 0.55, blue: 0.68))
            }
            Image(systemName: symbol)
                .font(.system(size: size * 0.5, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(color.gradient, in: .rect(cornerRadius: size * 0.2))
        }
    }
}

/// 실행 중인 프로그램의 아이콘. 윈도우 기본 프로그램은 직접 그린 것을, 나머지는 실행 파일에 든 것을 쓴다.
struct WindowIcon: View {
    let executable: String
    let size: CGFloat

    var body: some View {
        let name = executable.split(separator: "\\").last?.lowercased() ?? ""
        if let known = BottleProgram.builtIn.first(where: { !name.isEmpty && $0.command.lowercased().split(separator: "\\").last.map(String.init) == name }) {
            ProgramIcon(kind: known.kind, size: size)
        } else if name == "conhost.exe" { // 명령 프롬프트의 창은 이 프로그램이 띄운다.
            ProgramIcon(kind: .terminal, size: size)
        } else {
            ProgramIcon(program: BottleProgram(name: name, kind: .installed, command: executable, arguments: [], iconPath: executable), size: size)
        }
    }
}
