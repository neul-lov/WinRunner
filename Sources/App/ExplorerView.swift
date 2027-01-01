import AppKit
import Core
import SwiftUI

@MainActor @Observable
final class ExplorerModel {
    let files: BottleFiles
    @ObservationIgnored private weak var mode: WindowsMode?
    private(set) var folder: URL
    private(set) var items: [BottleFiles.Item] = []
    private(set) var back: [URL] = []
    private(set) var forward: [URL] = []
    var picked = FileSelection()
    var selection: Set<String> {
        get { picked.ids }
        set { picked = FileSelection(newValue) }
    }
    var renaming: String?
    /// 찾는 말을 바꿔 가려진 파일은 고른 것에서도 뺀다. 보이지 않는 파일을 지우거나 옮기지 않게 한다.
    var query = "" { didSet { if query != oldValue { picked.keep(shown.map(\.id)) } } }
    var order = BottleFiles.Order() { didSet { items.sort(by: order.comes) } }
    /// 파일을 누를 때마다 올린다. 찾기 칸에 있던 커서를 목록으로 옮겨야 화살표와 지우기 키가 고른 파일에 듣는다.
    private(set) var clicks = 0
    /// 큰 아이콘으로 볼 때 한 줄에 놓인 수
    @ObservationIgnored var columns = 1
    var asList = false
    var address = ""

    init(files: BottleFiles, folder: URL, mode: WindowsMode) {
        self.files = files
        self.folder = folder
        self.mode = mode
        reload()
    }

    var title: String { folder.path == files.drive.path ? "로컬 디스크 (C:)" : Self.name(of: folder) }
    var shown: [BottleFiles.Item] { query.isEmpty ? items : items.filter { $0.name.localizedCaseInsensitiveContains(query) } }
    var selected: [URL] { shown.filter { selection.contains($0.id) }.map(\.url) }
    var canGoUp: Bool { folder.path != files.drive.path }

    static func name(of folder: URL) -> String {
        ["Desktop": "바탕 화면", "Documents": "문서", "Downloads": "다운로드", "Pictures": "사진", "Music": "음악", "Videos": "동영상"][folder.lastPathComponent]
            ?? folder.lastPathComponent
    }

    func reload() {
        // 보고 있던 폴더가 지워졌으면 남아 있는 위쪽 폴더를 보여 준다.
        while canGoUp, !FileManager.default.fileExists(atPath: folder.path) { folder = folder.deletingLastPathComponent() }
        address = files.windowsPath(folder)
        do { items = try files.list(folder).sorted(by: order.comes) } catch {
            items = []
            mode?.show("폴더를 열지 못했습니다: \(error.localizedDescription)")
        }
        picked.keep(shown.map(\.id))
    }

    func go(_ url: URL) {
        guard files.contains(url) else { mode?.show("윈도우 밖의 폴더는 열 수 없습니다."); return }
        guard url.standardizedFileURL.path != folder.standardizedFileURL.path else { return reload() }
        back.append(folder)
        forward = []
        show(url)
    }

    func goBack() { if let url = back.popLast() { forward.append(folder); show(url) } }
    func goForward() { if let url = forward.popLast() { back.append(folder); show(url) } }
    func goUp() { if canGoUp { go(folder.deletingLastPathComponent()) } }

    func goToAddress() {
        if let url = files.folder(at: address) { go(url) } else {
            mode?.show("'\(address)' 폴더를 찾을 수 없습니다.")
            address = files.windowsPath(folder)
        }
    }

    private func show(_ url: URL) {
        folder = url
        query = ""
        selection = []
        renaming = nil
        reload()
    }

    func click(_ id: String, toggling: Bool = false, extending: Bool = false) {
        picked.click(id, in: shown.map(\.id), toggling: toggling, extending: extending)
        clicks += 1
    }

    func open(_ item: BottleFiles.Item) { if item.isFolder { go(item.url) } else { mode?.open(item.url) } }

    func create(folder isFolder: Bool) {
        mode?.attempt {
            let url = try files.create(folder: isFolder, named: isFolder ? "새 폴더" : "새 텍스트 문서.txt", in: folder)
            reload()
            selection = [url.path]
            renaming = url.path
        }
    }
}

struct ExplorerView: View {
    @Environment(WindowsMode.self) private var mode
    @Bindable var model: ExplorerModel
    @FocusState private var focused: Bool

    var body: some View {
        let theme = mode.settings.theme
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ToolButton("chevron.left", "뒤로", enabled: !model.back.isEmpty) { model.goBack() }
                ToolButton("chevron.right", "앞으로", enabled: !model.forward.isEmpty) { model.goForward() }
                ToolButton("arrow.up", "위로", enabled: model.canGoUp) { model.goUp() }
                ToolButton("arrow.clockwise", "새로 고침") { model.reload() }
                TextField("", text: $model.address)
                    .textFieldStyle(.plain).font(.system(size: 12)).onSubmit { model.goToAddress() }
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(theme.field, in: .rect(cornerRadius: 4))
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(theme.line) }
                TextField("\(model.title) 검색", text: $model.query)
                    .textFieldStyle(.plain).font(.system(size: 12))
                    .padding(.horizontal, 10).frame(width: 200, height: 30)
                    .background(theme.field, in: .rect(cornerRadius: 4))
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(theme.line) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            HStack(spacing: 4) {
                Menu {
                    Button("폴더") { model.create(folder: true) }
                    Button("텍스트 문서") { model.create(folder: false) }
                } label: { Label("새로 만들기", systemImage: "plus.circle") }
                    .menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 6)
                Divider().frame(height: 18)
                ToolButton("scissors", "잘라내기", enabled: !model.selection.isEmpty) { mode.clipboard = (model.selected, true) }
                ToolButton("doc.on.doc", "복사", enabled: !model.selection.isEmpty) { mode.clipboard = (model.selected, false) }
                ToolButton("clipboard", "붙여넣기") { mode.paste(into: model.folder) }
                ToolButton("character.cursor.ibeam", "이름 바꾸기", enabled: model.selection.count == 1) { model.renaming = model.selection.first }
                ToolButton("trash", "맥 휴지통으로 옮기기", enabled: !model.selection.isEmpty) { mode.trash(model.selected) }
                Divider().frame(height: 18)
                Menu {
                    ForEach(BottleFiles.Order.Key.allCases, id: \.self) { key in
                        Button { model.order.choose(key) } label: {
                            if model.order.key == key { Label(key.title, systemImage: model.order.isReversed ? "chevron.down" : "chevron.up") } else { Text(key.title) }
                        }
                    }
                } label: { Label("정렬", systemImage: "arrow.up.arrow.down") }
                    .menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 6)
                ToolButton("square.and.arrow.down", "맥에서 파일 가져오기") { mode.importFromMac(into: model.folder) }
                Spacer()
                ToolButton(model.asList ? "square.grid.2x2" : "list.bullet", model.asList ? "큰 아이콘" : "자세히") { model.asList.toggle() }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
            Rectangle().fill(theme.line).frame(height: 1)
            HStack(spacing: 0) {
                sidebar(theme)
                Rectangle().fill(theme.line).frame(width: 1)
                content(theme)
            }
            .background(theme.layer)
            HStack {
                Text("\(model.shown.count)개 항목" + (model.selection.isEmpty ? "" : "   \(model.selection.count)개 선택함"))
                Spacer()
            }
            .font(.system(size: 11)).foregroundStyle(theme.secondary)
            .padding(.horizontal, 12).frame(height: 24)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(phases: [.down, .repeat]) { press in key(press) }
        .onChange(of: model.clicks) { focused = true }
        .onChange(of: mode.filesVersion) { model.reload() }
        .onChange(of: model.renaming) { if model.renaming == nil { focused = true } }
        // Wine 프로그램이 파일을 저장하고 돌아왔을 때 바로 보이게 한다.
        .onChange(of: mode.focused) { model.reload() }
    }

    private func key(_ press: KeyPress) -> KeyPress.Result {
        guard model.renaming == nil, !ShellWindow.isTyping else { return .ignored }
        let command = press.modifiers.contains(.command) || press.modifiers.contains(.control)
        if !command, let steps = steps(press.key) {
            model.picked.move(steps, in: model.shown.map(\.id), extending: press.modifiers.contains(.shift))
            return .handled
        }
        guard press.phase == .down else { return .ignored }
        switch command ? KeyPress.latin(press.key) : press.key {
        case .return where model.selection.count == 1: model.items.first { model.selection.contains($0.id) }.map(model.open)
        case _ where press.isDelete && !command: model.goUp()
        case .deleteForward: mode.trash(model.selected)
        case _ where press.isDelete: mode.trash(model.selected)
        case "c" where command: mode.clipboard = (model.selected, false)
        case "x" where command: mode.clipboard = (model.selected, true)
        case "v" where command: mode.paste(into: model.folder)
        case "a" where command: model.selection = Set(model.shown.map(\.id))
        case "z" where command: mode.untrash()
        default: return .ignored
        }
        return .handled
    }

    /// 화살표 키가 몇 칸을 움직이는지. 자세히 보기에서는 위아래만 있다.
    private func steps(_ key: KeyEquivalent) -> Int? {
        switch key {
        case .upArrow: model.asList ? -1 : -model.columns
        case .downArrow: model.asList ? 1 : model.columns
        case .leftArrow where !model.asList: -1
        case .rightArrow where !model.asList: 1
        default: nil
        }
    }

    private func sidebar(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach([("Desktop", "menubar.dock.rectangle"), ("Documents", "doc.text"), ("Downloads", "arrow.down.to.line"),
                     ("Pictures", "photo"), ("Music", "music.note"), ("Videos", "film")], id: \.0) { name, symbol in
                place(ExplorerModel.name(of: URL(filePath: name)), symbol, model.files.userFolder(name), theme)
            }
            Rectangle().fill(theme.line).frame(height: 1).padding(.vertical, 6)
            place(MacShare.folderName, "folder.badge.person.crop", MacShare(files: model.files).sharedFolder, theme)
            place("로컬 디스크 (C:)", "internaldrive", model.files.drive, theme)
            Spacer()
        }
        .padding(8)
        .frame(width: 190)
    }

    private func place(_ name: String, _ symbol: String, _ url: URL, _ theme: Theme) -> some View {
        Button { model.go(url) } label: {
            Label(name, systemImage: symbol)
                .font(.system(size: 12))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background(model.folder.path == url.path ? theme.hover : .black.opacity(0.001), in: .rect(cornerRadius: 4))
        }
        .buttonStyle(.plain)
    }

    private func content(_ theme: Theme) -> some View {
        ScrollViewReader { reader in
        ScrollView {
            if model.asList {
                LazyVStack(spacing: 0) {
                    header(theme)
                    ForEach(model.shown) { item in
                        FileCell(item: item, files: model.files, isSelected: model.selection.contains(item.id), renaming: $model.renaming, asList: true, theme: theme)
                            .modifier(FileActions(item: item, model: model))
                    }
                }
                .padding(.horizontal, 10)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100, maximum: 120), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(model.shown) { item in
                        FileCell(item: item, files: model.files, isSelected: model.selection.contains(item.id), renaming: $model.renaming, asList: false, theme: theme)
                            .modifier(FileActions(item: item, model: model))
                    }
                }
                .onGeometryChange(for: Int.self) { max(1, Int(($0.size.width + 6) / 106)) } action: { model.columns = $0 }
                .padding(10)
            }
            if model.shown.isEmpty {
                Text(model.query.isEmpty ? "이 폴더는 비어 있습니다." : "검색 결과가 없습니다.")
                    .font(.system(size: 12)).foregroundStyle(theme.secondary).padding(.top, 40).frame(maxWidth: .infinity)
            }
        }
        .onChange(of: model.picked.cursor) { if let id = model.picked.cursor { reader.scrollTo(id) } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.layer)
        .contentShape(.rect)
        .onTapGesture { model.selection = []; focused = true }
        .contextMenu {
            Button("새 폴더") { model.create(folder: true) }
            Button("새 텍스트 문서") { model.create(folder: false) }
            Divider()
            Button("붙여넣기") { mode.paste(into: model.folder) }
            if !mode.trashed.isEmpty { Button("지우기 취소") { mode.untrash() } }
            Button("맥에서 파일 가져오기…") { mode.importFromMac(into: model.folder) }
            Button("새로 고침") { model.reload() }
        }
    }

    /// 누르면 그 기준으로 정렬하고, 다시 누르면 거꾸로 한다.
    private func header(_ theme: Theme) -> some View {
        HStack {
            title(.name).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 30)
            title(.date).frame(width: 150, alignment: .leading)
            title(.size).frame(width: 80, alignment: .trailing)
        }
        .font(.system(size: 12))
        .foregroundStyle(theme.secondary)
        .padding(.horizontal, 8)
        .frame(height: 28)
    }

    private func title(_ key: BottleFiles.Order.Key) -> some View {
        Button { model.order.choose(key) } label: {
            HStack(spacing: 4) {
                Text(key.title)
                if model.order.key == key { Image(systemName: model.order.isReversed ? "chevron.down" : "chevron.up").font(.system(size: 8)) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private extension BottleFiles.Order.Key {
    var title: String { switch self { case .name: "이름"; case .date: "수정한 날짜"; case .size: "크기" } }
}

extension WindowsMode {
    func paste(into folder: URL) {
        guard let (urls, moving) = ownClipboard else { return pasteFromBoard(into: folder) }
        if moving { clipboard = nil } // 두 번 붙여넣지 않게 먼저 비운다.
        paste(urls, moving: moving, into: folder)
    }

    func paste(_ urls: [URL], moving: Bool, into folder: URL) {
        guard let files else { return }
        // 게임 폴더처럼 큰 것을 복사하는 동안에도 화면이 멈추지 않게 뒤에서 한다.
        let work = begin(moving ? "옮기는 중…" : "복사하는 중…", name: moving ? "파일 옮기기" : "파일 복사")
        Task {
            let slow = Task {
                try await Task.sleep(for: .milliseconds(500))
                showWork()
            }
            let problem = await Task.detached { () -> String? in
                do { try files.paste(urls, into: folder, moving: moving); return nil } catch { return error.localizedDescription }
            }.value
            slow.cancel()
            end(work)
            if let problem {
                show(problem)
                // 옮기지 못하고 남은 것은 다시 붙여넣을 수 있게 돌려놓는다.
                let left = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
                if moving, self.clipboard == nil, !left.isEmpty { self.clipboard = (left, true) }
            } else if case .success = await slow.result { show(moving ? "옮겼습니다." : "복사했습니다.") }
            filesChanged()
        }
    }

    func trash(_ urls: [URL]) {
        guard let files, !urls.isEmpty else { return }
        attempt {
            var gone: [(trashed: URL, old: URL)] = []
            defer { if !gone.isEmpty { trashed = trashed.suffix(9) + [gone] } }
            for url in urls { if let place = try files.trash(url) { gone.append((place, url)) } }
        }
    }

    /// 마지막에 지운 것을 원래 자리로 되돌린다.
    func untrash() {
        guard let files, let last = trashed.popLast() else { return }
        // 맥 휴지통을 비워 하나가 없어졌어도 나머지는 되돌린다. 맥에서 막은 것처럼 다시 하면 될 수 있는 것은 목록에 남긴다.
        let (left, problem) = files.putBack(last)
        if !left.isEmpty { trashed.append(left) }
        if let problem { show(problem) }
        filesChanged()
    }

    /// 압축을 풀고, 푼 폴더를 보여 준다. 암호가 있으면 물어본다.
    func unpack(_ file: URL, password: String? = nil) {
        guard let files, unpacking[file] == nil else { return showWork() }
        let work = begin("압축을 푸는 중… 멈추려면 압축 파일을 오른쪽 클릭하세요.", name: "압축 풀기"), current = runner?.bottle.id
        showWork()
        let task = Task.detached { try Archive.unpack(file, in: files, password: password) }
        unpacking[file] = task
        Task {
            let result = await task.result
            unpacking[file] = nil
            end(work)
            guard runner?.bottle.id == current else { return }
            switch result {
            case .success(let folder):
                hideWork()
                filesChanged()
                if isOn, !isLocked { openExplorer(folder) }
            case .failure(Archive.Problem.needsPassword) where isOn && !isLocked:
                hideWork()
                openShell(.password(PasswordRequest(file: file, again: password != nil) { [weak self] in self?.unpack(file, password: $0) }))
            case .failure(is CancellationError): show("압축 풀기를 멈췄습니다.")
            case .failure(let error): show(error.localizedDescription, seconds: 8)
            }
        }
    }

    func rename(_ url: URL, to name: String) {
        guard let files else { return }
        let name = url.hasDirectoryPath ? name.trimmingCharacters(in: .whitespaces) : BottleFiles.keepingType(of: url.lastPathComponent, in: name)
        attempt { try files.rename(url, to: name) }
    }
}

private struct FileActions: ViewModifier {
    @Environment(WindowsMode.self) private var mode
    let item: BottleFiles.Item
    let model: ExplorerModel

    func body(content: Content) -> some View {
        content
            .modifier(FileClick(open: { model.open(item) }) {
                let keys = NSEvent.modifierFlags
                model.click(item.id, toggling: keys.contains(.command) || keys.contains(.control), extending: keys.contains(.shift))
            })
            .contextMenu { FileMenu(urls: model.selection.contains(item.id) ? model.selected : [item.url], open: { model.open(item) }, rename: { model.selection = [item.id]; model.renaming = item.id }) }
    }
}

/// 윈도우처럼 누르는 순간 고르고, 두 번 누르면 연다.
struct FileClick: ViewModifier {
    let open: () -> Void
    let select: () -> Void
    @State private var pressed = false

    init(open: @escaping () -> Void, select: @escaping () -> Void) {
        self.open = open
        self.select = select
    }

    func body(content: Content) -> some View {
        content.simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !pressed else { return }
                pressed = true
                select()
            }
            .onEnded { value in
                pressed = false
                if NSApp.currentEvent?.clickCount == 2, abs(value.translation.width) + abs(value.translation.height) < 6 { open() }
            })
    }
}

/// 탐색기와 바탕화면의 파일을 오른쪽 클릭했을 때
struct FileMenu: View {
    @Environment(WindowsMode.self) private var mode
    /// 여러 개를 골랐으면 고른 것 모두에 듣는다.
    let urls: [URL]
    let open: () -> Void
    let rename: () -> Void

    var body: some View {
        if urls.count == 1, let url = urls.first {
            Button("열기", action: open)
            if let task = mode.unpacking[url] {
                Button("압축 풀기 멈추기") { task.cancel() }
            } else if Archive.opens(url) {
                Button("압축 풀기") { mode.unpack(url) }
            }
            // 그림이나 동영상은 이 앱이 바로 보여 준다. 윈도우에 설치한 프로그램으로도 열 수 있게 한다.
            if ViewerModel.Content(url) != nil { Button("윈도우 프로그램으로 열기") { mode.openInWindows(url) } }
            Divider()
        }
        Button("잘라내기") { mode.clipboard = (urls, true) }
        Button("복사") { mode.clipboard = (urls, false) }
        if urls.count == 1 { Button("이름 바꾸기", action: rename) }
        Button(urls.count == 1 ? "맥 휴지통으로 옮기기" : "\(urls.count)개를 맥 휴지통으로 옮기기") { mode.trash(urls) }
    }
}

/// 밝은 배경에서도 흰 글자와 아이콘이 읽히게 한다.
struct DesktopShadow: ViewModifier {
    var on = true
    func body(content: Content) -> some View {
        content.shadow(color: on ? .black.opacity(0.9) : .clear, radius: 1, y: 1).shadow(color: on ? .black.opacity(0.55) : .clear, radius: 3)
    }
}

/// 파일 하나의 아이콘과 이름
struct FileCell: View {
    @Environment(WindowsMode.self) private var mode
    let item: BottleFiles.Item
    let files: BottleFiles
    let isSelected: Bool
    @Binding var renaming: String?
    let asList: Bool
    let theme: Theme
    var onDesktop = false

    var body: some View {
        let layout = asList ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 5))
        layout {
            icon.modifier(DesktopShadow(on: onDesktop && !item.isFolder))
            if renaming == item.id {
                NameField(name: item.name) { new in
                    renaming = nil
                    if let new { mode.rename(item.url, to: new) }
                }
            } else {
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(onDesktop ? .white : theme.text)
                    .modifier(DesktopShadow(on: onDesktop))
                    .lineLimit(asList ? 1 : 2)
                    .multilineTextAlignment(asList ? .leading : .center)
                    .frame(maxWidth: .infinity, alignment: asList ? .leading : .center)
            }
            if asList {
                Text(item.modified, format: .dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
                    .frame(width: 150, alignment: .leading)
                Text(item.isFolder ? "" : item.size.formatted(.byteCount(style: .file))).frame(width: 80, alignment: .trailing)
            }
        }
        .font(.system(size: 12))
        .padding(asList ? EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8) : EdgeInsets(top: 8, leading: 4, bottom: 6, trailing: 4))
        .frame(height: asList ? 28 : 96, alignment: asList ? .center : .top)
        .background(isSelected ? (onDesktop ? .white.opacity(0.24) : theme.accent.opacity(0.18)) : .black.opacity(0.001), in: .rect(cornerRadius: 4))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var label: String {
        if item.isFolder { return ExplorerModel.name(of: item.url) }
        return ["lnk", "url"].contains(item.url.pathExtension.lowercased()) ? item.url.deletingPathExtension().lastPathComponent : item.name
    }

    private var icon: some View { FileIcon(item: item, files: files, size: asList ? 18 : 44, color: onDesktop ? .white : theme.secondary) }
}

/// 파일의 종류를 알리는 그림. 프로그램은 자기 아이콘, 사진은 작은 사진이다.
struct FileIcon: View {
    let item: BottleFiles.Item
    let files: BottleFiles
    let size: CGFloat
    let color: Color

    var body: some View {
        let type = item.url.pathExtension.lowercased()
        if item.isFolder {
            Image(systemName: "folder.fill").resizable().scaledToFit()
                .foregroundStyle(.linearGradient(colors: [Color(red: 1, green: 0.85, blue: 0.42), Color(red: 0.96, green: 0.69, blue: 0.18)], startPoint: .top, endPoint: .bottom))
                .frame(width: size, height: size)
        } else if ["exe", "lnk", "url", "ico"].contains(type) {
            ProgramIcon(program: BottleProgram(file: item.url, in: files), size: size)
        } else if ViewerModel.Content(item.url)?.hasPicture == true {
            Thumbnail(item: item, size: size)
        } else {
            let symbol = switch type {
            case "txt", "log", "ini", "rtf", "md": "doc.text"
            case "zip", "7z", "rar", "cab": "doc.zipper"
            case "mp3", "wav", "ogg", "flac": "music.note"
            case "avi", "mkv", "wmv": "film"
            case "msi": "shippingbox"
            case "dll", "sys": "gearshape"
            default: "doc"
            }
            Image(systemName: symbol).resizable().scaledToFit()
                .foregroundStyle(color)
                .padding(size * 0.1)
                .frame(width: size, height: size)
        }
    }
}

private struct NameField: View {
    let name: String
    let done: (String?) -> Void
    @State private var text = ""
    @State private var finished = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12))
            .focused($focused)
            .onAppear { text = name; focused = true }
            .onSubmit { finish(text) }
            .onExitCommand { finish(nil) }
            // 윈도우처럼 다른 곳을 누르면 적은 이름으로 바뀐다.
            .onChange(of: focused) { old, new in if old, !new { finish(text) } }
    }

    private func finish(_ name: String?) {
        guard !finished else { return }
        finished = true
        done(name)
    }
}

struct ToolButton: View {
    @Environment(WindowsMode.self) private var mode
    let symbol: String
    let help: String
    let enabled: Bool
    let action: () -> Void
    @State private var hovering = false

    init(_ symbol: String, _ help: String, enabled: Bool = true, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.enabled = enabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .frame(width: 32, height: 30)
                .background(hovering && enabled ? mode.settings.theme.hover : .black.opacity(0.001), in: .rect(cornerRadius: 4))
                .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
