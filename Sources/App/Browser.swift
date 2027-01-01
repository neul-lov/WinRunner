import AppKit
import Core
import SwiftUI
import WebKit

/// 윈도우 모드의 인터넷 창. 맥에 들어 있는 WebKit으로 그려서 아무것도 설치하지 않은 보틀에서도 바로 된다.
/// 받은 파일은 보틀의 다운로드 폴더에 들어가고, 거기서 바로 설치할 수 있다.
@MainActor @Observable
final class BrowserModel: NSObject {
    static let home = URL(string: "https://www.google.com/?hl=ko")!

    struct Item: Identifiable {
        let id = UUID()
        let file: URL
        var state = State.running
        enum State: Equatable { case running, done, failed(String) }
    }

    private(set) var title = "인터넷"
    private(set) var address = ""
    private(set) var progress = 1.0
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var problem: String?
    private(set) var items: [Item] = []
    @ObservationIgnored let view: WKWebView
    @ObservationIgnored private weak var mode: WindowsMode?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var downloads: [ObjectIdentifier: (download: WKDownload, item: UUID)] = [:]
    @ObservationIgnored private var wanted: URL?

    /// 게임이나 윈도우 프로그램이 연 창인지. 거기서 열린 새 창도 그렇다.
    private let isFromProgram: Bool

    /// 새 창으로 열리는 링크는 WebKit이 준 설정을 그대로 써야 한다.
    init(mode: WindowsMode, configuration: WKWebViewConfiguration? = nil, isFromProgram: Bool = false) {
        self.mode = mode
        self.isFromProgram = isFromProgram
        let settings = configuration ?? WKWebViewConfiguration()
        view = WKWebView(frame: .zero, configuration: settings)
        super.init()
        // 내려받기 페이지가 맥용이 아니라 윈도우용 파일을 주게 한다.
        view.customUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
        view.allowsBackForwardNavigationGestures = true
        view.navigationDelegate = self
        view.uiDelegate = self
        observations = [
            view.observe(\.title) { [weak self] _, _ in MainActor.assumeIsolated { self?.refresh() } },
            view.observe(\.url) { [weak self] _, _ in MainActor.assumeIsolated { self?.refresh() } },
            view.observe(\.estimatedProgress) { [weak self] _, _ in MainActor.assumeIsolated { self?.refresh() } },
            view.observe(\.isLoading) { [weak self] _, _ in MainActor.assumeIsolated { self?.refresh() } },
            view.observe(\.canGoBack) { [weak self] _, _ in MainActor.assumeIsolated { self?.refresh() } },
            view.observe(\.canGoForward) { [weak self] _, _ in MainActor.assumeIsolated { self?.refresh() } },
        ]
        if configuration == nil { load(Self.home) }
    }

    private func refresh() {
        title = view.title.flatMap { $0.isEmpty ? nil : $0 } ?? "인터넷"
        address = (view.url ?? wanted)?.absoluteString ?? ""
        progress = view.isLoading ? view.estimatedProgress : 1
        canGoBack = view.canGoBack
        canGoForward = view.canGoForward
    }

    func load(_ url: URL) {
        problem = nil
        wanted = url
        view.load(URLRequest(url: url))
        refresh()
    }

    func open(_ text: String) { WebAddress.url(for: text).map(load) }

    func reload() { if problem != nil, let wanted { load(wanted) } else { view.reload() } }

    /// 창을 닫을 때. 소리가 계속 나지 않게 하고 받던 파일은 지운다.
    func stop() {
        observations = []
        view.stopLoading()
        view.loadHTMLString("", baseURL: nil)
        for (download, item) in downloads.values {
            download.cancel { _ in }
            if let file = items.first(where: { $0.id == item })?.file { try? FileManager.default.removeItem(at: file) }
        }
        downloads = [:]
    }

    func openItem(_ item: Item) { if item.state == .done { mode?.open(item.file) } }
    func clearItems() { items.removeAll { $0.state != .running } }

    /// 게임의 계정 연결 페이지는 숨은 틀(iframe)로 127.0.0.1에서 기다리는 게임에 결과를 알린다. 윈도우 브라우저는 이것을 허용하지만
    /// WebKit은 https 페이지 안의 http라서 막으므로, 같은 요청을 대신 보낸다. 받은 내용은 쓰지 않는다. 주소에 로그인 정보가 들 수 있어 기록하지 않는다.
    /// 아무 웹페이지나 맥에서 도는 다른 서버를 부르지 못하게, 프로그램이 연 창에서 이 윈도우의 프로그램이 기다리는 포트로만 보낸다.
    private func answerProgram(_ request: URLRequest) async {
        guard isFromProgram, request.httpMethod == "GET", let port = request.url?.port, let runner = mode?.runner,
              await Task.detached(operation: { runner.isListening(on: port) }).value else { return }
        var request = request
        request.timeoutInterval = 10
        let settings = URLSessionConfiguration.ephemeral
        settings.connectionProxyDictionary = [:]
        let session = URLSession(configuration: settings)
        session.dataTask(with: request).resume()
        session.finishTasksAndInvalidate()
    }

    private func finish(_ download: WKDownload, _ state: Item.State) {
        guard let entry = downloads.removeValue(forKey: ObjectIdentifier(download)),
              let index = items.firstIndex(where: { $0.id == entry.item }) else { return }
        items[index].state = state
        if state != .done { try? FileManager.default.removeItem(at: items[index].file) }
        mode?.filesChanged()
        mode?.quitIfDone()
    }

    private func ask(_ message: String, from frame: WKFrameInfo, buttons: [String], field: String? = nil) async -> (Bool, String) {
        let alert = NSAlert()
        alert.messageText = frame.securityOrigin.host
        alert.informativeText = String(message.prefix(1000))
        buttons.forEach { alert.addButton(withTitle: $0) }
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        if let field {
            input.stringValue = field
            alert.accessoryView = input
        }
        alert.window.level = .modeFlyout
        guard let window = view.window else { return (false, "") }
        let answer = await alert.beginSheetModal(for: window)
        return (answer == .alertFirstButtonReturn, input.stringValue)
    }
}

extension BrowserModel: WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        guard ["http", "https", "about", "blob", "data"].contains(url.scheme?.lowercased() ?? "") else {
            // steam:// 같은 주소로 맥의 앱이 열리지 않게 한다. 사용자가 누른 것만 윈도우에 넘긴다.
            if action.navigationType == .linkActivated, url.scheme?.lowercased() == "steam" {
                mode?.run(BottleProgram(name: "Steam", kind: .installed, command: "start.exe", arguments: [url.absoluteString]))
            }
            return .cancel
        }
        if let frame = action.targetFrame, !frame.isMainFrame, action.sourceFrame.securityOrigin.protocol == "https", WebAddress.isLoopback(url) {
            await answerProgram(action.request)
            return .cancel
        }
        return action.shouldPerformDownload ? .download : .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let attached = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") == true
        return response.canShowMIMEType && !attached ? .allow : .download
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { problem = nil }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        wanted = webView.url ?? wanted // 마지막에 친 주소가 아니라 보던 페이지를 다시 연다.
        problem = "페이지가 갑자기 멈췄습니다. 새로고침해 주세요."
    }

    private func failed(_ error: Error) {
        let error = error as NSError
        // 취소했거나 내려받기로 바뀐 것은 오류가 아니다.
        if error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102) { return }
        if let url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL { wanted = url }
        problem = error.localizedDescription
    }

    // MARK: 새 창, 대화 상자

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let mode else { return nil }
        let model = BrowserModel(mode: mode, configuration: configuration, isFromProgram: isFromProgram)
        mode.openShell(.browser(model))
        return model.view
    }

    func webViewDidClose(_ webView: WKWebView) { view.window?.close() }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await ask(message, from: frame, buttons: ["확인"])
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await ask(message, from: frame, buttons: ["확인", "취소"]).0
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo) async -> String? {
        let (ok, text) = await ask(prompt, from: frame, buttons: ["확인", "취소"], field: defaultText ?? "")
        return ok ? text : nil
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let picker = NSOpenPanel()
        picker.allowsMultipleSelection = parameters.allowsMultipleSelection
        picker.canChooseDirectories = parameters.allowsDirectories
        picker.directoryURL = mode?.files?.userFolder("Downloads")
        picker.level = .modeFlyout
        NSApp.activate()
        return await picker.begin() == .OK ? picker.urls : nil
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo,
                 type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }

    // MARK: 내려받기

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        guard let files = mode?.files else { return nil }
        do {
            let file = try files.newDownload(named: suggestedFilename, taken: mode?.downloading ?? [])
            let item = Item(file: file)
            items.insert(item, at: 0)
            downloads[ObjectIdentifier(download)] = (download, item.id)
            return file
        } catch {
            mode?.show(error.localizedDescription)
            return nil
        }
    }

    func downloadDidFinish(_ download: WKDownload) { finish(download, .done) }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) { finish(download, .failed(error.localizedDescription)) }
}

private struct WebPage: NSViewRepresentable {
    let view: WKWebView
    func makeNSView(context: Context) -> WKWebView { view }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

struct BrowserView: View {
    @Environment(WindowsMode.self) private var mode
    let model: BrowserModel
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        let theme = mode.settings.theme
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ToolButton("arrow.left", "뒤로") { model.view.goBack() }.disabled(!model.canGoBack)
                ToolButton("arrow.right", "앞으로") { model.view.goForward() }.disabled(!model.canGoForward)
                ToolButton("arrow.clockwise", "새로고침") { model.reload() }
                ToolButton("house", "처음 페이지") { model.load(BrowserModel.home) }
                TextField("주소나 검색어를 입력하세요", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($typing)
                    .onSubmit { typing = false; model.open(text) }
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(theme.field, in: .capsule)
                    .overlay { Capsule().strokeBorder(typing ? theme.accent : theme.line) }
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 8)
            .frame(height: 42)
            Rectangle().fill(theme.line).frame(height: 1)
                .overlay(alignment: .leading) {
                    GeometryReader { area in
                        Rectangle().fill(theme.accent).frame(width: model.progress < 1 ? area.size.width * model.progress : 0, height: 2)
                    }
                }
            WebPage(view: model.view)
                .overlay {
                    if let problem = model.problem {
                        VStack(spacing: 12) {
                            Text("페이지를 열 수 없습니다").font(.system(size: 18, weight: .semibold))
                            Text(problem).font(.system(size: 13)).foregroundStyle(theme.secondary).multilineTextAlignment(.center)
                            Button("다시 시도") { model.reload() }
                        }
                        .padding(40)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.layer)
                    }
                }
            if !model.items.isEmpty { downloads(theme) }
        }
        .onChange(of: model.address, initial: true) { if !typing { text = model.address } }
        .onChange(of: typing) { if !typing { text = model.address } }
    }

    private func downloads(_ theme: Theme) -> some View {
        HStack(spacing: 8) {
            ForEach(model.items.prefix(3)) { item in
                Button { model.openItem(item) } label: {
                    HStack(spacing: 8) {
                        switch item.state {
                        case .running: ProgressView().controlSize(.small)
                        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.file.lastPathComponent).lineLimit(1)
                            switch item.state {
                            case .running: Text("받는 중").foregroundStyle(theme.secondary)
                            case .done: Text("눌러서 열기").foregroundStyle(theme.secondary)
                            case .failed(let reason): Text("받지 못함: \(reason)").foregroundStyle(theme.secondary).lineLimit(1)
                            }
                        }
                    }
                    .font(.system(size: 12))
                    .padding(.horizontal, 10)
                    .frame(maxWidth: 260, minHeight: 38, alignment: .leading)
                    .background(theme.layer, in: .rect(cornerRadius: 5))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            if let files = mode.files { ToolButton("folder", "다운로드 폴더 열기") { mode.openExplorer(files.userFolder("Downloads")) } }
            ToolButton("xmark", "목록 닫기") { model.clearItems() }
        }
        .padding(8)
        .background(theme.mica)
    }
}
