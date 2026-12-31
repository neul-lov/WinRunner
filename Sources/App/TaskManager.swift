import Core
import SwiftUI

/// 작업 관리자. 읽고 끝내는 일은 모두 이 앱이 맥에 직접 하므로 게임이나 Wine이 멈춰 있어도 된다.
/// 도우미에는 창이 답하는지만 묻고, 도우미까지 답이 없으면 윈도우 전체가 멈춘 것으로 본다.
@MainActor @Observable
final class TaskManagerModel {
    enum Page: String, CaseIterable, Identifiable {
        case processes = "프로세스", performance = "성능", details = "세부 정보", settings = "설정"
        var id: String { rawValue }
        var symbol: String {
            switch self { case .processes: "square.grid.2x2"; case .performance: "waveform.path.ecg"; case .details: "list.bullet"; case .settings: "gearshape" }
        }
    }
    enum Column: String { case name = "이름", status = "상태", cpu = "CPU", memory = "메모리", disk = "디스크", gpu = "GPU", pid = "PID", user = "사용자 이름", threads = "스레드", bits = "아키텍처", path = "경로" }
    enum Selection: Hashable { case group(String), process(WindowsProcess.ID) }
    /// 끝내기 전에 한 번 더 묻는 것
    enum Question: Equatable { case system(name: String, [WindowsProcess.ID]), everything, app }

    var page: Page
    var query = ""
    var selection: Selection?
    var expanded = Set<String>()
    var sort = (column: Column.name, descending: false)
    var detailSort = (column: Column.name, descending: false)
    var question: Question?
    private(set) var snapshot = TaskSnapshot()
    private(set) var groups: [TaskGroup] = []
    private(set) var history: [MachineLoad] = []
    /// 창 도우미도 답이 없다. 프로그램 하나가 아니라 윈도우 전체가 멈춘 것이다.
    private(set) var isWineSilent = false
    /// 끝내라고 해서 끝나는 중인 것
    private(set) var ending = Set<WindowsProcess.ID>()
    static let points = 60

    /// WinRunner가 멈춰 지킴이가 직접 연 창인지, 그 뒤에 WinRunner가 다시 답했는지, 지킴이 창에 알릴 말
    var isAlone: Bool { mode?.keeper != nil }
    private(set) var isAppAnswering = false
    private(set) var notice: String?

    @ObservationIgnored private weak var mode: WindowsMode?
    @ObservationIgnored private let runner: WineRunner
    @ObservationIgnored private let monitor: TaskMonitor
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var hung = Set<BottleWindow.ID>()
    @ObservationIgnored private var heard = ProcessInfo.processInfo.systemUptime
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var hasChosen = false

    init(runner: WineRunner, mode: WindowsMode) {
        self.mode = mode
        self.runner = runner
        monitor = TaskMonitor(runner: runner)
        page = Page(rawValue: mode.settings.tasksPage) ?? .processes
        loop = Task { [weak self] in
            await self?.refresh() // 비율은 두 번 재야 나오므로 곧바로 한 번 더 잰다.
            try? await Task.sleep(for: .milliseconds(300))
            while !Task.isCancelled {
                guard let self else { return }
                let speed = mode.settings.tasksSpeed
                if self.isShown, speed > 0 { await self.refresh() } else { self.heard = ProcessInfo.processInfo.systemUptime }
                try? await Task.sleep(for: .seconds(self.isShown && speed > 0 ? speed : 0.5))
            }
        }
    }

    func stop() {
        loop?.cancel()
        mode?.helper?.send(.watch(false))
    }

    private var isShown: Bool {
        if isAlone { return true }
        guard let mode, mode.isOn, !mode.isLocked else { return false }
        return mode.shellWindows.contains { if case .tasks(let model) = $0.kind { model === self && !$0.isMinimizedInMode } else { false } }
    }

    /// 도우미가 답이 없는 창을 알려 왔다.
    func heard(_ windows: Set<BottleWindow.ID>) {
        hung = windows
        heard = ProcessInfo.processInfo.systemUptime
    }

    func refresh() async {
        guard let mode else { return }
        ticks += 1
        if !isWineSilent || ticks % 5 == 0 { mode.helper?.send(.watch(true)) }
        var new = await monitor.sample()
        new.processes = TaskGroup.settle(new.processes, windows: mode.windows)
        let names = await monitor.gameNames(Set(new.processes.map(\.path)))
        guard !Task.isCancelled else { return }
        // Wine이 막 켜지는 동안에는 도우미가 늦게 준비된다.
        let silent = !isAlone && ProcessInfo.processInfo.systemUptime - heard > (mode.isHelperReady ? 6 : 25)
        if isWineSilent != silent { isWineSilent = silent }
        snapshot = new
        ending.formIntersection(new.processes.map(\.id))
        let alive = Set(new.processes.map { $0.path.lowercased() })
        // 도우미가 멈추면 창 목록도 멈춘다. 이미 끝난 프로그램의 창은 뺀다.
        let shown = mode.keeper?.windowOwners()
        isAppAnswering = mode.keeper?.isAppAnswering ?? true
        groups = TaskGroup.make(new.processes, windows: mode.windows.filter { alive.contains($0.executable.lowercased()) }, hung: hung, owners: mode.windowOwners(), games: names, visible: shown?.visible ?? [])
        #if DEBUG
        if isAlone, ticks == 1 { print("keeper first list", TaskSignal.now); fflush(stdout) }
        #endif
        if new.machine.cpu != nil { history = (history + [new.machine]).suffix(Self.points + 1) }
        switch selection {
        case .group(let id) where !groups.contains { $0.id == id }: selection = nil
        case .process(let id) where !new.processes.contains { $0.id == id }: selection = nil
        default: break
        }
        // 전체 화면 게임이 멈추면 마우스를 못 쓸 수도 있다. 게임을 미리 골라 두어 Delete만 누르면 끝낼 수 있게 한다.
        if !hasChosen, !groups.isEmpty {
            hasChosen = true
            let games = mode.gameWindows
            if selection == nil, let game = groups.first(where: { $0.section != .system && ($0.windows.contains { games.contains($0.id) } || $0.processes.contains { shown?.games.contains($0.id.pid) == true }) }) { selection = .group(game.id) }
        }
    }

    func resetHistory() { history = [] }

    // MARK: 줄

    func shown(_ section: TaskGroup.Section) -> [TaskGroup] {
        let found = groups.filter { $0.section == section && matches([$0.name] + $0.processes.flatMap { [$0.name, "\($0.id.pid)"] } + $0.windows.map(\.title)) }
        return sorted(found, sort) { group, column in
            switch column {
            case .cpu: group.cpu ?? 0
            case .memory: Double(group.memory)
            case .disk: group.disk ?? 0
            case .gpu: group.gpu ?? 0
            case .status: group.isHung ? 1 : 0
            default: nil
            }
        } text: { group, _ in group.name }
    }

    var details: [WindowsProcess] {
        sorted(snapshot.processes.filter { matches([$0.name, $0.title, "\($0.id.pid)"]) }, detailSort) { process, column in
            switch column {
            case .cpu: process.cpu ?? 0
            case .memory: Double(process.memory)
            case .pid: Double(process.id.pid)
            case .threads: Double(process.threads)
            case .status: isHung(process) ? 1 : 0
            default: nil
            }
        } text: { process, column in
            switch column { case .user: process.user; case .path: process.path; case .bits: process.is32Bit == true ? "x86" : "x64"; default: process.name }
        }
    }

    private func matches(_ texts: [String]) -> Bool { query.isEmpty || texts.contains { $0.localizedCaseInsensitiveContains(query) } }

    private func sorted<T>(_ list: [T], _ sort: (column: Column, descending: Bool), number: (T, Column) -> Double?, text: (T, Column) -> String) -> [T] {
        list.sorted { a, b in
            if let x = number(a, sort.column), let y = number(b, sort.column) {
                if x != y { return sort.descending ? x > y : x < y }
                return text(a, .name).localizedStandardCompare(text(b, .name)) == .orderedAscending
            }
            return text(a, sort.column).localizedStandardCompare(text(b, sort.column)) == (sort.descending ? .orderedDescending : .orderedAscending)
        }
    }

    func isHung(_ process: WindowsProcess) -> Bool { groups.contains { $0.hung.contains(process.id) } }

    func status(_ process: WindowsProcess) -> String { process.isSuspended ? "일시 중단됨" : isHung(process) ? "응답 없음" : "실행 중" }

    /// 위아래 화살표로 옮겨 다니는 순서
    private var rows: [Selection] {
        if page == .details { return details.map { .process($0.id) } }
        return TaskGroup.Section.allCases.flatMap(shown).flatMap { group in
            [.group(group.id)] + (expanded.contains(group.id) && group.processes.count > 1 ? group.processes.map { .process($0.id) } : [])
        }
    }

    func move(by step: Int) {
        let rows = rows
        guard !rows.isEmpty else { return }
        let now = selection.flatMap(rows.firstIndex) ?? (step > 0 ? -1 : rows.count)
        selection = rows[max(0, min(rows.count - 1, now + step))]
    }

    func showDetails(of group: TaskGroup) {
        query = ""
        page = .details
        selection = group.processes.first.map { .process($0.id) }
    }

    // MARK: 끝내기

    var canEnd: Bool { selection != nil && (page == .processes || page == .details) }

    func endSelected() {
        guard canEnd, question == nil else { return }
        switch selection {
        case .group(let id): groups.first { $0.id == id }.map(end)
        case .process(let id): snapshot.processes.first { $0.id == id }.map { end([$0], name: $0.title) }
        case nil: break
        }
    }

    func end(_ group: TaskGroup) { end(group.processes, name: group.name) }

    private func end(_ processes: [WindowsProcess], name: String) {
        if processes.contains(where: \.isServer) { question = .everything }
        else if processes.contains(where: \.isSystem) { question = .system(name: name, processes.map(\.id)) }
        else { end(processes.map(\.id), name: name) }
    }

    private func end(_ ids: [WindowsProcess.ID], name: String) {
        ending.formUnion(ids)
        Task {
            let left = await monitor.end(ids)
            ending.subtract(ids)
            if !left.isEmpty { say("\(name.withObjectParticle) 끝내지 못했습니다. '윈도우 모두 끝내기'를 눌러 보세요.", seconds: 10) }
            await refresh()
        }
    }

    private func say(_ text: String, seconds: Double) {
        if isAlone { notice = text } else { mode?.show(text, seconds: seconds) }
    }

    /// WinRunner의 답을 기다릴 수 없으므로 지킴이가 직접 모두 끝낸다.
    private func endEverythingAlone() {
        notice = "윈도우를 모두 끝내는 중…"
        Task { [runner] in
            let failed = await Task.detached { () -> Bool in do { try runner.forceStop(); return false } catch { return true } }.value
            notice = failed ? "끝나지 않는 윈도우 프로그램이 있습니다. 맥을 다시 시작해야 할 수 있습니다." : "윈도우를 모두 끝냈습니다."
            await refresh()
        }
    }

    func answer(_ yes: Bool) {
        let asked = question
        question = nil
        guard yes else { return }
        switch asked {
        case .system(let name, let ids): end(ids, name: name)
        case .everything: if isAlone { endEverythingAlone() } else { mode?.restartWindows() }
        case .app: mode?.keeper?.restartApp()
        case nil: break
        }
    }
}

// MARK: 화면

struct TaskManagerView: View {
    @Environment(WindowsMode.self) private var mode
    @Bindable var model: TaskManagerModel
    @State private var isWide = false
    @FocusState private var focused: Bool

    var body: some View {
        let theme = mode.settings.theme
        HStack(spacing: 0) {
            sidebar(theme)
            VStack(spacing: 0) {
                header(theme)
                if model.isAlone { alone(theme) }
                if model.isWineSilent { silence(theme) }
                Rectangle().fill(theme.line).frame(height: 1)
                switch model.page {
                case .processes: ProcessTable(model: model)
                case .performance: PerformanceView(model: model)
                case .details: DetailTable(model: model)
                case .settings: TaskSettings(model: model)
                }
            }
            .background(theme.layer)
            .clipShape(.rect(topLeadingRadius: 8))
        }
        .overlay { if let question = model.question { ask(question, theme) } }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onChange(of: model.page) { focused = true }
        .onKeyPress(phases: [.down, .repeat]) { key($0) }
    }

    private func key(_ press: KeyPress) -> KeyPress.Result {
        if model.question != nil {
            switch press.key {
            case .return: model.answer(true)
            case .escape: model.answer(false)
            default: return .ignored
            }
            return .handled
        }
        guard !ShellWindow.isTyping else { return .ignored }
        switch press.key {
        case _ where press.isDelete || press.key == .deleteForward: if press.phase == .down { model.endSelected() }
        case .upArrow: model.move(by: -1)
        case .downArrow: model.move(by: 1)
        case .rightArrow: if case .group(let id) = model.selection { model.expanded.insert(id) }
        case .leftArrow: if case .group(let id) = model.selection { model.expanded.remove(id) }
        default: return .ignored
        }
        return .handled
    }

    private func sidebar(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            item("line.3.horizontal", "탐색 열기", isOn: false, theme) { isWide.toggle() }
            ForEach(TaskManagerModel.Page.allCases) { page in
                if page == .settings { Spacer() }
                item(page.symbol, page.rawValue, isOn: model.page == page, theme) { model.page = page }
            }
        }
        .padding(4)
        .frame(width: isWide ? 180 : 48)
    }

    private func item(_ symbol: String, _ name: String, isOn: Bool, _ theme: Theme, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: isWide ? 14 : 0) {
                Image(systemName: symbol).font(.system(size: 14)).frame(width: 16)
                if isWide, symbol != "line.3.horizontal" { Text(name).font(.system(size: 13)) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(isOn ? theme.hover : .black.opacity(0.001), in: .rect(cornerRadius: 4))
            .overlay(alignment: .leading) { if isOn { Capsule().fill(theme.accent).frame(width: 3, height: 16) } }
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    private func header(_ theme: Theme) -> some View {
        HStack(spacing: 8) {
            Text(model.page.rawValue).font(.system(size: 14, weight: .semibold))
            Spacer()
            if model.page == .processes || model.page == .details {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(theme.secondary)
                    TextField("이름 또는 PID 검색", text: $model.query).textFieldStyle(.plain).font(.system(size: 12))
                }
                .padding(.horizontal, 10)
                .frame(width: 200, height: 28)
                .background(theme.field, in: .rect(cornerRadius: 4))
                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(theme.line) }
            }
            if !model.isAlone { BarButton(symbol: "macwindow.badge.plus", name: "새 작업 실행", theme: theme) { mode.openShell(.run) } }
            if model.page == .processes || model.page == .details {
                BarButton(symbol: "nosign", name: "작업 끝내기", enabled: model.canEnd, theme: theme) { model.endSelected() }
            }
            Menu {
                Button("윈도우 모두 끝내기…") { model.question = .everything }
            } label: { Image(systemName: "ellipsis").font(.system(size: 13)) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 30, height: 28)
                .accessibilityLabel("더 보기")
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
    }

    /// 도우미까지 답이 없을 때. 하나씩 끝내도 되지만, 그래도 풀리지 않으면 모두 끝내야 한다.
    private func silence(_ theme: Theme) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text("윈도우 전체가 응답하지 않습니다. 멈춘 프로그램을 끝내도 그대로면 모두 끝내세요.").font(.system(size: 12))
            Spacer()
            Button("윈도우 모두 끝내기") { model.question = .everything }.font(.system(size: 12))
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(.orange.opacity(0.14))
    }

    /// WinRunner가 멈춰 따로 연 창에 늘 보이는 줄
    private func alone(_ theme: Theme) -> some View {
        HStack(spacing: 10) {
            Image(systemName: model.isAppAnswering ? "info.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(model.isAppAnswering ? theme.accent : .orange)
            Text(model.notice ?? (model.isAppAnswering ? "WinRunner가 다시 응답합니다. 이 창은 닫아도 됩니다."
                : "WinRunner가 응답하지 않아 작업 관리자만 따로 열었습니다. 어느 프로그램이 멈췄는지는 표시하지 못합니다.")).font(.system(size: 12)).lineLimit(2)
            Spacer()
            Button("WinRunner 다시 시작") { model.question = .app }.font(.system(size: 12))
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background((model.isAppAnswering ? theme.accent : .orange).opacity(0.14))
    }

    private func ask(_ question: TaskManagerModel.Question, _ theme: Theme) -> some View {
        let (title, text, yes) = switch question {
        case .system(let name, _): ("\(name.withObjectParticle) 끝낼까요?", "윈도우가 쓰는 프로세스입니다. 끝내면 윈도우가 불안정해지거나 다른 프로그램이 함께 꺼질 수 있습니다.", "끝내기")
        case .app: ("WinRunner를 다시 시작할까요?", "멈춘 윈도우 화면을 끝내고 다시 엽니다. 켜 둔 윈도우 프로그램은 그대로 남습니다.", "다시 시작")
        case .everything: ("윈도우를 모두 끝낼까요?", "게임, 스팀, 뒤에서 도는 것까지 모두 바로 끝냅니다. 저장하지 않은 내용은 사라집니다. 맥 앱은 그대로입니다.", "모두 끝내기")
        }
        return ZStack {
            Color.black.opacity(0.3)
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button(yes) { model.answer(true) }.keyboardShortcut(.defaultAction)
                    Button("취소") { model.answer(false) }.keyboardShortcut(.cancelAction)
                }
                .padding(.top, 8)
            }
            .padding(22)
            .frame(width: 400)
            .background(theme.layer, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line) }
        }
    }
}

private struct BarButton: View {
    let symbol: String, name: String
    var enabled = true
    let theme: Theme
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(name, systemImage: symbol).font(.system(size: 12))
                .padding(.horizontal, 10).frame(height: 28)
                .background(hovering && enabled ? theme.hover : .black.opacity(0.001), in: .rect(cornerRadius: 4))
                .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hovering = $0 }
    }
}

private extension String {
    /// '을'이나 '를'을 붙인다. 한글이 아닌 글자로 끝나면 어느 쪽인지 알 수 없어 둘 다 적는다.
    var withObjectParticle: String {
        guard let last = unicodeScalars.last?.value, (0xAC00...0xD7A3).contains(last) else { return self + "을(를)" }
        return self + ((last - 0xAC00) % 28 == 0 ? "를" : "을")
    }
}

private enum Format {
    static func percent(_ value: Double?) -> String {
        guard let value else { return "" }
        let n = value * 100
        return n < 0.05 ? "0%" : n < 9.95 ? String(format: "%.1f%%", n) : String(format: "%.0f%%", n)
    }
    static func whole(_ value: Double?) -> String { value.map { "\(Int(($0 * 100).rounded()))%" } ?? "" }
    static func megabytes(_ value: UInt64) -> String { String(format: "%.1fMB", Double(value) / 1_048_576) }
    static func gigabytes(_ value: UInt64) -> String { String(format: "%.1fGB", Double(value) / 1_073_741_824) }
    static func rate(_ value: Double?) -> String {
        guard let value else { return "" }
        let n = value / 1_048_576
        return n < 0.05 ? "0MB/s" : String(format: "%.1fMB/s", n)
    }
    static func small(_ value: Double?) -> String {
        guard let value else { return "" }
        return value < 1_048_576 ? String(format: "%.0fKB/s", value / 1024) : String(format: "%.1fMB/s", value / 1_048_576)
    }
}

/// 열 제목. 누르면 그 열로 정렬하고, 다시 누르면 거꾸로 한다.
private struct Head: View {
    let column: TaskManagerModel.Column
    var total: String?
    var width: CGFloat?
    var alignment = Alignment.trailing
    @Binding var sort: (column: TaskManagerModel.Column, descending: Bool)
    let theme: Theme

    var body: some View {
        Button {
            let numeric = [.cpu, .memory, .disk, .gpu, .status].contains(column)
            sort = sort.column == column ? (column, !sort.descending) : (column, numeric)
        } label: {
            VStack(alignment: alignment == .leading ? .leading : .trailing, spacing: 1) {
                Image(systemName: sort.descending ? "chevron.down" : "chevron.up").font(.system(size: 7, weight: .bold)).opacity(sort.column == column ? 0.7 : 0)
                if let total { Text(total).font(.system(size: 15)).monospacedDigit() }
                Text(column.rawValue).font(.system(size: 11)).foregroundStyle(theme.secondary)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: width ?? .infinity, maxHeight: .infinity, alignment: alignment == .leading ? .bottomLeading : .bottomTrailing)
            .padding(.bottom, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) { Rectangle().fill(theme.line).frame(width: 1) }
    }
}

private struct ProcessTable: View {
    @Environment(WindowsMode.self) private var mode
    @Bindable var model: TaskManagerModel
    private static let status: CGFloat = 92, number: CGFloat = 86

    var body: some View {
        let theme = mode.settings.theme, machine = model.snapshot.machine
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Head(column: .name, alignment: .leading, sort: $model.sort, theme: theme)
                Head(column: .status, width: Self.status, alignment: .leading, sort: $model.sort, theme: theme)
                Head(column: .cpu, total: Format.whole(machine.cpu), width: Self.number, sort: $model.sort, theme: theme)
                Head(column: .memory, total: Format.whole(machine.memory), width: Self.number, sort: $model.sort, theme: theme)
                Head(column: .disk, total: Format.rate(machine.diskRead.map { $0 + (machine.diskWrite ?? 0) }), width: Self.number, sort: $model.sort, theme: theme)
                Head(column: .gpu, total: Format.whole(machine.gpu), width: Self.number, sort: $model.sort, theme: theme)
            }
            .frame(height: 56)
            .help("위의 숫자는 맥 전체의 사용량입니다.")
            Rectangle().fill(theme.line).frame(height: 1)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(TaskGroup.Section.allCases, id: \.self) { section in
                            let groups = model.shown(section)
                            if !groups.isEmpty {
                                Text("\(section.name)(\(groups.count))").font(.system(size: 13, weight: .semibold))
                                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading).padding(.leading, 12)
                                ForEach(groups) { rows($0, theme) }
                            }
                        }
                    }
                    .padding(.bottom, 12)
                }
                .onChange(of: model.selection) { if let chosen = model.selection { scroll.scrollTo(chosen) } }
            }
        }
    }

    @ViewBuilder private func rows(_ group: TaskGroup, _ theme: Theme) -> some View {
        let isOpen = model.expanded.contains(group.id), canOpen = group.processes.count > 1 || !group.windows.isEmpty
        let isSuspended = group.processes.contains(where: \.isSuspended)
        row(.group(group.id), theme) {
            Button { if isOpen { model.expanded.remove(group.id) } else { model.expanded.insert(group.id) } } label: {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold)).frame(width: 20, height: 28).contentShape(.rect)
            }
            .buttonStyle(.plain).opacity(canOpen ? 0.7 : 0).disabled(!canOpen)
            .accessibilityLabel(isOpen ? "축소" : "확장")
            WindowIcon(executable: icon(group), size: 18)
            Text(group.name + (group.processes.count > 1 ? " (\(group.processes.count))" : "")).lineLimit(1)
        } status: {
            group.isHung ? "응답 없음" : isSuspended ? "일시 중단됨" : ""
        } values: { (group.cpu, group.memory, group.disk, group.gpu) }
        .contextMenu {
            if canOpen { Button(isOpen ? "축소" : "확장") { if isOpen { model.expanded.remove(group.id) } else { model.expanded.insert(group.id) } } }
            if let window = group.windows.first(where: { !$0.isDialog }) { Button("전환") { mode.bring(.wine(window)) } }
            Button("작업 끝내기") { model.selection = .group(group.id); model.end(group) }
            Divider()
            Button("세부 정보로 이동") { model.showDetails(of: group) }
            if !model.isAlone, let folder = folder(group) { Button("파일 위치 열기") { mode.openExplorer(folder) } }
        }
        if isOpen {
            if group.processes.count > 1 {
                ForEach(group.processes) { process in
                    row(.process(process.id), theme) {
                        Color.clear.frame(width: 28, height: 1)
                        WindowIcon(executable: process.path, size: 16)
                        Text(process.title).lineLimit(1)
                    } status: {
                        model.isHung(process) ? "응답 없음" : process.isSuspended ? "일시 중단됨" : ""
                    } values: { (process.cpu, process.memory, process.disk, process.gpu) }
                }
            }
            ForEach(group.windows) { window in
                HStack(spacing: 8) {
                    Image(systemName: "macwindow").font(.system(size: 11)).foregroundStyle(theme.secondary)
                    Text(window.title).lineLimit(1)
                    Spacer()
                }
                .font(.system(size: 12)).padding(.leading, 62).frame(height: 28)
                .contentShape(.rect)
                .onTapGesture(count: 2) { mode.bring(.wine(window)) }
            }
        }
    }

    private func row(_ id: TaskManagerModel.Selection, _ theme: Theme, @ViewBuilder name: () -> some View, status: () -> String,
                     values: () -> (cpu: Double?, memory: UInt64, disk: Double?, gpu: Double?)) -> some View {
        let isChosen = model.selection == id, status = status(), v = values(), total = Double(max(1, model.snapshot.machine.memoryTotal))
        return HStack(spacing: 0) {
            HStack(spacing: 8) { name(); Spacer(minLength: 0) }.padding(.leading, 6).frame(maxWidth: .infinity)
            Text(status).foregroundStyle(status == "응답 없음" ? Color.red : theme.secondary).padding(.horizontal, 8).frame(width: Self.status, alignment: .leading)
            cell(Format.percent(v.cpu), v.cpu ?? 0, theme)
            cell(Format.megabytes(v.memory), Double(v.memory) / total, theme)
            cell(Format.rate(v.disk), (v.disk ?? 0) / 200_000_000, theme)
            cell(Format.percent(v.gpu), v.gpu ?? 0, theme)
        }
        .font(.system(size: 12))
        .frame(height: 30)
        .background(isChosen ? theme.accent.opacity(0.22) : .black.opacity(0.001))
        .overlay(alignment: .leading) { if isChosen { Capsule().fill(theme.accent).frame(width: 3, height: 16) } }
        .contentShape(.rect)
        .onTapGesture { model.selection = id }
        .id(id)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }

    /// 많이 쓸수록 진하게 칠한다.
    private func cell(_ text: String, _ load: Double, _ theme: Theme) -> some View {
        Text(text).monospacedDigit().padding(.horizontal, 8)
            .frame(width: Self.number, height: 30, alignment: .trailing)
            .background(theme.accent.opacity(0.05 + 0.40 * min(1, max(0, load)).squareRoot()))
    }

    private func icon(_ group: TaskGroup) -> String { group.windows.first?.executable ?? group.processes.first?.path ?? "" }

    private func folder(_ group: TaskGroup) -> URL? {
        guard let path = group.processes.first?.path, let slash = path.lastIndex(of: "\\") else { return nil }
        return mode.files?.folder(at: String(path[...slash]))
    }
}

private struct DetailTable: View {
    @Environment(WindowsMode.self) private var mode
    @Bindable var model: TaskManagerModel

    var body: some View {
        let theme = mode.settings.theme
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                head(.name, 190, theme); head(.pid, 64, theme); head(.status, 84, theme); head(.user, 88, theme); head(.cpu, 58, theme)
                head(.memory, 82, theme); head(.threads, 58, theme); head(.bits, 70, theme); head(.path, nil, theme)
            }
            .frame(height: 34)
            Rectangle().fill(theme.line).frame(height: 1)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) { ForEach(model.details) { row($0, theme) } }.padding(.bottom, 12)
                }
                .onAppear { if let chosen = model.selection { scroll.scrollTo(chosen) } }
                .onChange(of: model.selection) { if let chosen = model.selection { scroll.scrollTo(chosen) } }
            }
        }
    }

    private func head(_ column: TaskManagerModel.Column, _ width: CGFloat?, _ theme: Theme) -> some View {
        Head(column: column, width: width, alignment: .leading, sort: $model.detailSort, theme: theme)
    }

    private func row(_ process: WindowsProcess, _ theme: Theme) -> some View {
        let id = TaskManagerModel.Selection.process(process.id), isChosen = model.selection == id, status = model.status(process)
        func text(_ value: String, _ width: CGFloat?) -> some View {
            Text(value).lineLimit(1).truncationMode(.middle).padding(.horizontal, 8).frame(maxWidth: width ?? .infinity, alignment: .leading)
        }
        return HStack(spacing: 0) {
            HStack(spacing: 6) { WindowIcon(executable: process.path, size: 16); Text(process.name).lineLimit(1); Spacer(minLength: 0) }.padding(.horizontal, 8).frame(width: 190)
            text("\(process.id.pid)", 64)
            text(status, 84).foregroundStyle(status == "응답 없음" ? Color.red : theme.text)
            text(process.user, 88)
            text(Format.percent(process.cpu), 58)
            text(Format.megabytes(process.memory), 82)
            text("\(process.threads)", 58)
            text(process.is32Bit.map { $0 ? "x86" : "x64" } ?? "", 70)
            text(process.path, nil)
        }
        .font(.system(size: 12)).monospacedDigit()
        .frame(height: 26)
        .background(isChosen ? theme.accent.opacity(0.22) : .black.opacity(0.001))
        .contentShape(.rect)
        .onTapGesture { model.selection = id }
        .contextMenu { Button("작업 끝내기") { model.selection = id; model.endSelected() } }
        .id(id)
    }
}

private struct PerformanceView: View {
    @Environment(WindowsMode.self) private var mode
    let model: TaskManagerModel
    @State private var chosen = Kind.cpu

    private enum Kind: String, CaseIterable, Identifiable {
        case cpu = "CPU", memory = "메모리", disk = "디스크", network = "네트워크", gpu = "GPU"
        var id: String { rawValue }
        var color: Color {
            switch self {
            case .cpu: Color(red: 0.07, green: 0.49, blue: 0.73); case .memory: Color(red: 0.55, green: 0.07, blue: 0.68); case .disk: Color(red: 0.30, green: 0.65, blue: 0.05)
            case .network: Color(red: 0.65, green: 0.31, blue: 0.04); case .gpu: Color(red: 0.30, green: 0.35, blue: 0.80)
            }
        }
        func value(_ load: MachineLoad) -> Double {
            switch self {
            case .cpu: load.cpu ?? 0; case .memory: load.memory; case .gpu: load.gpu ?? 0
            case .disk: (load.diskRead ?? 0) + (load.diskWrite ?? 0); case .network: (load.received ?? 0) + (load.sent ?? 0)
            }
        }
        var isRate: Bool { self == .disk || self == .network }
    }

    private static let chip: String = {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var text = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &text, &size, nil, 0)
        return String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }()

    var body: some View {
        let theme = mode.settings.theme, load = model.snapshot.machine
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 2) { ForEach(Kind.allCases) { card($0, load, theme) } }.padding(8)
            }
            .frame(width: 210)
            Rectangle().fill(theme.line).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(chosen.rawValue).font(.system(size: 26, weight: .semibold))
                        Spacer()
                        Text(chosen == .cpu || chosen == .gpu ? Self.chip : chosen == .memory ? Format.gigabytes(load.memoryTotal) : "").font(.system(size: 14))
                    }
                    let top = scale(chosen)
                    HStack {
                        Text(chosen == .memory ? "메모리 사용량" : chosen.isRate ? "처리량" : "이용률(%)")
                        Spacer()
                        Text(chosen.isRate ? Format.small(top) : chosen == .memory ? Format.gigabytes(load.memoryTotal) : "100%")
                    }
                    .font(.system(size: 11)).foregroundStyle(theme.secondary)
                    Chart(values: model.history.map { chosen.value($0) / top }, color: chosen.color, grid: true, theme: theme).frame(height: 240)
                    HStack { Text("\(Int((Double(TaskManagerModel.points) * max(mode.settings.tasksSpeed, 0.5)).rounded()))초"); Spacer(); Text("0") }
                        .font(.system(size: 11)).foregroundStyle(theme.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading, spacing: 14) {
                        ForEach(facts(load), id: \.0) { name, value in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).font(.system(size: 11)).foregroundStyle(theme.secondary)
                                Text(value).font(.system(size: 18)).monospacedDigit()
                            }
                        }
                    }
                    .padding(.top, 6)
                    Text("맥 전체의 값입니다. 맥 앱이 쓰는 것도 들어 있습니다.").font(.system(size: 11)).foregroundStyle(theme.secondary).padding(.top, 4)
                }
                .padding(20)
            }
        }
    }

    /// 양을 그리는 그래프의 맨 위. 지금까지의 가장 큰 값이 들어가게 두 배씩 늘린다.
    private func scale(_ kind: Kind) -> Double {
        guard kind.isRate else { return 1 }
        let most = model.history.map(kind.value).max() ?? 0
        var top = 102_400.0
        while top < most { top *= 2 }
        return top
    }

    private func card(_ kind: Kind, _ load: MachineLoad, _ theme: Theme) -> some View {
        let text = switch kind {
        case .cpu: Format.whole(load.cpu)
        case .memory: "\(Format.gigabytes(load.memoryUsed)) (\(Format.whole(load.memory)))"
        case .disk: Format.rate(load.diskRead.map { $0 + (load.diskWrite ?? 0) })
        case .network: "S: \(Format.small(load.sent)) R: \(Format.small(load.received))"
        case .gpu: Format.whole(load.gpu)
        }
        return Button { chosen = kind } label: {
            HStack(spacing: 10) {
                Chart(values: model.history.map { [top = scale(kind)] in kind.value($0) / top }, color: kind.color, grid: false, theme: theme).frame(width: 64, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.rawValue).font(.system(size: 14))
                    Text(text).font(.system(size: 11)).foregroundStyle(theme.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(chosen == kind ? theme.hover : .black.opacity(0.001), in: .rect(cornerRadius: 4))
        }
        .buttonStyle(.plain)
    }

    private func facts(_ load: MachineLoad) -> [(String, String)] {
        let info = ProcessInfo.processInfo
        switch chosen {
        case .cpu:
            let up = Int(info.systemUptime), processes = model.snapshot.processes
            return [("이용률", Format.whole(load.cpu)), ("윈도우 프로세스", "\(processes.count)"), ("윈도우 스레드", "\(processes.reduce(0) { $0 + $1.threads })"),
                    ("코어", "\(info.activeProcessorCount)"), ("맥이 켜져 있던 시간", String(format: "%d:%02d:%02d:%02d", up / 86400, up / 3600 % 24, up / 60 % 60, up % 60))]
        case .memory:
            return [("사용 중(압축)", "\(Format.gigabytes(load.memoryUsed)) (\(Format.gigabytes(load.memoryCompressed)))"), ("사용 가능", Format.gigabytes(load.memoryTotal - load.memoryUsed)),
                    ("캐시됨", Format.gigabytes(load.memoryCached)), ("스왑", Format.gigabytes(load.swapUsed)),
                    ("윈도우 프로그램", Format.gigabytes(model.snapshot.processes.reduce(0) { $0 + $1.memory }))]
        case .disk: return [("읽기 속도", Format.small(load.diskRead)), ("쓰기 속도", Format.small(load.diskWrite))]
        case .network: return [("보내기", Format.small(load.sent)), ("받기", Format.small(load.received))]
        case .gpu: return [("이용률", Format.whole(load.gpu)), ("GPU 메모리(맥과 함께 씀)", Format.gigabytes(load.gpuMemory))]
        }
    }
}

/// 오른쪽 끝이 지금인 꺾은선
private struct Chart: View {
    let values: [Double]
    let color: Color
    let grid: Bool
    let theme: Theme

    var body: some View {
        Canvas { context, size in
            if grid {
                var lines = Path()
                for i in 1..<10 {
                    lines.move(to: CGPoint(x: 0, y: size.height * CGFloat(i) / 10)); lines.addLine(to: CGPoint(x: size.width, y: size.height * CGFloat(i) / 10))
                }
                for i in 1..<20 {
                    lines.move(to: CGPoint(x: size.width * CGFloat(i) / 20, y: 0)); lines.addLine(to: CGPoint(x: size.width * CGFloat(i) / 20, y: size.height))
                }
                context.stroke(lines, with: .color(color.opacity(0.16)), lineWidth: 0.5)
            }
            guard values.count > 1 else { return }
            let step = size.width / CGFloat(TaskManagerModel.points)
            let points = values.enumerated().map { i, value in
                CGPoint(x: size.width - CGFloat(values.count - 1 - i) * step, y: size.height * (1 - min(1, max(0, value))))
            }
            var line = Path()
            line.addLines(points)
            var area = line
            area.addLine(to: CGPoint(x: points.last!.x, y: size.height))
            area.addLine(to: CGPoint(x: points[0].x, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .color(color.opacity(0.14)))
            context.stroke(line, with: .color(color), lineWidth: 1)
        }
        .overlay { Rectangle().strokeBorder(color.opacity(0.7)) }
    }
}

private struct TaskSettings: View {
    @Environment(WindowsMode.self) private var mode
    let model: TaskManagerModel

    var body: some View {
        @Bindable var settings = mode.settings
        ScrollView {
            VStack(spacing: 8) {
                SettingRow(title: "기본 시작 페이지") {
                    Picker("", selection: $settings.tasksPage) { ForEach(TaskManagerModel.Page.allCases.filter { $0 != .settings }) { Text($0.rawValue).tag($0.rawValue) } }.labelsHidden().fixedSize()
                }
                SettingRow(title: "실시간 업데이트 속도") {
                    Picker("", selection: $settings.tasksSpeed) { Text("높음").tag(0.5); Text("보통").tag(1.0); Text("낮음").tag(4.0); Text("일시 중지됨").tag(0.0) }.labelsHidden().fixedSize()
                        .onChange(of: settings.tasksSpeed) { model.resetHistory() }
                }
                SettingRow(title: "항상 위에 표시", detail: "전체 화면 게임을 하는 동안에는 이 설정과 관계없이 게임 위에 나옵니다.") {
                    Toggle("", isOn: $settings.tasksOnTop).toggleStyle(.switch).labelsHidden().onChange(of: settings.tasksOnTop) { mode.placeLevels() }
                }
            }
            .padding(20)
        }
    }
}
