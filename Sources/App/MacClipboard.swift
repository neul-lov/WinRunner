import AppKit
import Core

/// 앱이 그리는 탐색기와 바탕화면을 맥의 클립보드에 잇고, 공유 폴더를 챙긴다.
///
/// 글자와 그림, 윈도우 안의 파일은 Wine이 맥 클립보드와 직접 주고받는다. 여기서는 맥과 윈도우를 오갈 때만 한 번씩 보고,
/// 맥에 있는 동안에는 번호가 바뀌었는지만 가끔 본다(markFromBehind).
extension WindowsMode {
    nonisolated static var board: NSPasteboard {
        #if DEBUG
        // 시험이 사용자의 클립보드를 읽거나 지우지 않게 한다.
        let environment = ProcessInfo.processInfo.environment
        if environment["WINRUNNER_INVISIBLE"] != nil { return NSPasteboard(name: .init(environment["WINRUNNER_BOARD"] ?? "winrunner-share-test")) }
        #endif
        return .general
    }

    nonisolated private static let filenames = NSPasteboard.PasteboardType("NSFilenamesPboardType")

    nonisolated private static func fileURLs() -> [URL] {
        let board = board
        // 윈도우 프로그램이 복사한 파일은 이 종류로 달라고 한 번 해야 채워진다. 그전에는 주소로 읽으면 비어 있다.
        if let types = board.types, types.contains(filenames), !types.contains(.fileURL) { _ = board.propertyList(forType: filenames) }
        return (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map(\.standardizedFileURL)
    }

    nonisolated private static var types: [String] { board.types?.map(\.rawValue) ?? [] }

    private var share: MacShare? { files.map { MacShare(files: $0) } }

    // MARK: 탐색기에서 복사하기와 붙여넣기

    /// 탐색기에서 복사한 파일을 Finder와 윈도우 프로그램에도 붙일 수 있게 한다.
    func publishClipboard(replacing old: (urls: [URL], moving: Bool)?) {
        let board = Self.board
        if let clipboard {
            guard !clipboard.urls.isEmpty else { return }
            board.clearContents()
            board.writeObjects(clipboard.urls.map { $0 as NSURL })
            clipboardNumber = board.changeCount
        } else if old != nil, board.changeCount == clipboardNumber {
            board.clearContents() // 잘라내어 옮긴 파일은 이제 그 자리에 없다.
        }
    }

    /// 탐색기에서 복사한 뒤로 다른 것을 복사하지 않았으면 그 파일
    var ownClipboard: (urls: [URL], moving: Bool)? {
        guard let clipboard, !clipboard.urls.isEmpty, Self.board.changeCount == clipboardNumber else { return nil }
        return clipboard
    }

    /// 맥 앱이나 윈도우 프로그램에서 복사한 것을 붙여 넣는다.
    func pasteFromBoard(into folder: URL) {
        guard let files else { return }
        let urls = Self.fileURLs()
        guard !urls.isEmpty else { return pasteImage(into: folder) }
        let inside = urls.filter(files.contains), outside = urls.filter { !files.contains($0) }
        guard outside.isEmpty || !MacShare.isFromWindows(types: Self.types) else {
            return show("윈도우 프로그램이 가리킨 맥 파일은 가져오지 않습니다. Finder에서 복사해 붙여 넣으세요.")
        }
        if !inside.isEmpty { paste(inside, moving: false, into: folder) }
        if !outside.isEmpty { importFromMac(outside, into: folder) }
    }

    /// 화면을 찍은 그림처럼 파일이 아닌 그림은 파일로 만든다.
    private func pasteImage(into folder: URL) {
        let board = Self.board
        guard let files, let data = board.data(forType: .png)
            ?? board.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) })
        else { return show("붙여 넣을 파일이나 그림이 없습니다.") }
        attempt { try data.write(to: files.create(folder: false, named: "붙여 넣은 그림.png", in: folder)) }
    }

    // MARK: 맥과 윈도우를 오갈 때

    /// 격리 규칙은 윈도우 프로그램을 켤 때 정해지므로 도우미보다 먼저 부른다.
    func openShare() {
        guard let share, (try? share.prepareSharedFolder()) != nil, watchedFolder != share.sharedFolder else { return }
        shareWatch = MacShare.Watch(share)
        watchedFolder = share.sharedFolder
    }

    /// 윈도우로 들어올 때 맥에서 복사해 온 파일을 윈도우 프로그램이 읽을 수 있는 곳에 복사한다.
    func arriveFromMac() {
        guard let share else { return }
        filesChanged() // 맥에 있는 동안 공유 폴더에 넣은 것을 보인다.

        let number = Self.board.changeCount
        guard number != handedOver, Self.mayRead else { return }
        handedOver = number
        guard number != clipboardNumber, !MacShare.isFromWindows(types: Self.types) else { return }
        let urls = Self.fileURLs()
        Task {
            let result = await Task.detached { () -> MacShare.HandOver? in
                share.tidy(keeping: number)
                // 맥 경로로 복사한 공유 폴더의 파일도 넘긴다. 윈도우 프로그램은 맥 경로를 잘 다루지 못한다.
                return urls.allSatisfy { share.files.contains($0) && !share.files.isShared($0) } ? nil : share.handOver(urls, number: number)
            }.value
            let one = urls.first?.lastPathComponent.precomposedStringWithCanonicalMapping ?? ""
            let them = urls.count == 1 ? "'\(one)'을(를)" : "맥에서 복사한 파일 \(urls.count)개를"
            switch result {
            case .ready?: show("이제 \(them) 윈도우에서 붙여 넣을 수 있습니다.")
            case .tooBig?: show("너무 커서 \(them) 미리 가져오지 않았습니다. 파일 탐색기에서 붙여 넣으세요.")
            case .hidden?: show("숨은 폴더나 라이브러리에 있어 \(them) 미리 가져오지 않았습니다. 필요하면 파일 탐색기에서 붙여 넣으세요.")
            case .failed(let reason)?: show("맥에서 복사한 파일을 가져오지 못했습니다.\n" + reason)
            case nil: break
            }
        }
    }

    /// 맥으로 나갈 때 클립보드에 든 윈도우의 파일에 '받은 파일' 표시를 한다.
    func departToMac() {
        guard let share, Self.board.changeCount != markedNumber else { return }
        markedNumber = Self.board.changeCount
        // 윈도우 프로그램이 복사한 것은 그 프로그램에 물어 읽으므로, 대답이 늦어도 화면이 멈추지 않게 뒤에서 한다.
        Task.detached {
            let types = Self.types
            guard types.contains("NSFilenamesPboardType") || types.contains(NSPasteboard.PasteboardType.fileURL.rawValue) else { return }
            share.quarantine(Self.fileURLs())
        }
    }

    /// 맥에 있는 동안 뒤에서 도는 윈도우 프로그램이 복사한 파일에도 표시를 한다. 몇 초마다 부르므로, 맥 앱이 복사한 것은 종류만 보고 내용은 읽지 않는다.
    func markFromBehind() {
        guard !isOn, Self.board.changeCount != markedNumber else { return }
        if MacShare.isFromWindows(types: Self.types), Self.mayRead { departToMac() } else { markedNumber = Self.board.changeCount }
    }

    /// 맥 설정에서 이 앱이 클립보드를 읽을 때마다 묻게 했으면, 사용자가 붙여 넣을 때만 읽는다.
    private static var mayRead: Bool {
        if #available(macOS 15.4, *) { return board.accessBehavior != .ask && board.accessBehavior != .alwaysDeny }
        return true
    }

    /// 맥에서 공유 폴더를 Finder로 연다.
    func showSharedFolder() {
        guard let share, let folder = try? share.prepareSharedFolder() else { return }
        NSWorkspace.shared.open(folder)
    }
}
