import PDFKit

/// 링크를 눌러도 맥 앱이 열리지 않는 PDF 화면. PDFView는 그대로 두면 링크를 맥에 넘겨 사파리를 띄우고, file 주소면 그 파일까지 연다.
/// 그러면 보틀 안의 맥용 실행 파일이 격리 밖에서 켜질 수 있다.
@MainActor
final class LinkedPDFView: PDFView, @preconcurrency PDFViewDelegate {
    /// 인터넷 주소를 눌렀을 때
    var openPage: (URL) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        delegate = self
    }

    required init?(coder: NSCoder) { nil }

    private func follow(_ url: URL?) {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host()?.isEmpty == false else { return }
        openPage(url)
    }

    func pdfViewWillClick(onLink sender: PDFView, with url: URL) { follow(url) }
    func pdfViewOpenPDF(_ sender: PDFView, forRemoteGoToAction action: PDFActionRemoteGoTo) {}

    /// 같은 문서 안에서 옮겨 가는 것만 그대로 둔다.
    override func perform(_ action: PDFAction) {
        switch action {
        case let action as PDFActionURL: follow(action.url)
        case is PDFActionGoTo, is PDFActionNamed: super.perform(action)
        default: break
        }
    }

    /// 기본 메뉴에는 고른 글자를 맥 앱으로 찾거나 보내는 것이 있다. 복사만 남긴다.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard currentSelection?.string?.isEmpty == false else { return nil }
        let menu = NSMenu()
        menu.addItem(withTitle: "복사", action: #selector(copy(_:)), keyEquivalent: "").target = self
        return menu
    }
}
