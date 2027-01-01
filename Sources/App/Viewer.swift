import AVKit
import Core
import PDFKit
import QuickLookThumbnailing
import SwiftUI

/// 그림, PDF, 소리, 동영상을 보는 창. Wine에는 이런 파일을 제대로 보여 주는 프로그램이 없어 맥에 들어 있는 것으로 그린다.
@MainActor @Observable
final class ViewerModel {
    enum Content: Equatable {
        case picture, document, media(hasPicture: Bool)

        /// 맥이 열 수 없는 형식(avi, mkv 등)은 nil이고, 윈도우에 맡긴다.
        init?(_ file: URL) {
            switch file.pathExtension.lowercased() {
            case "png", "jpg", "jpeg", "gif", "bmp", "webp", "heic", "tif", "tiff": self = .picture
            case "pdf": self = .document
            case "mp4", "m4v", "mov": self = .media(hasPicture: true)
            case "mp3", "wav", "m4a", "aac", "flac": self = .media(hasPicture: false)
            default: return nil
            }
        }

        var hasPicture: Bool { self != .media(hasPicture: false) }
    }

    private(set) var file: URL
    private(set) var content: Content
    private(set) var player: AVPlayer?
    /// 망가졌거나 맥이 모르는 방식으로 만든 파일
    private(set) var isBroken = false
    private(set) var document: PDFDocument?
    private let files: BottleFiles
    var title: String { file.lastPathComponent }

    init(file: URL, files: BottleFiles) {
        self.file = file
        self.files = files
        content = Content(file) ?? .picture
        prepare()
    }

    /// 같은 폴더에 있는 앞이나 뒤의 그림. 끝에서는 처음으로 돌아간다.
    func step(_ by: Int) {
        guard content == .picture, let all = try? files.list(file.deletingLastPathComponent()).filter({ !$0.isFolder && Content($0.url) == .picture && files.contains($0.url) }),
              !all.isEmpty else { return }
        let now = all.firstIndex { $0.name == file.lastPathComponent } ?? (by > 0 ? -1 : 0)
        file = all[(now + by + all.count) % all.count].url
        prepare()
    }

    private func prepare() {
        switch content {
        case .picture: isBroken = NSImage(contentsOf: file) == nil
        case .document:
            document = PDFDocument(url: file)
            isBroken = document == nil
        case .media:
            let asset = AVURLAsset(url: file)
            player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            player?.play()
            Task { if (try? await asset.load(.isPlayable)) != true { isBroken = true } }
        }
    }

    func stop() {
        player?.pause()
        player = nil
    }
}

struct ViewerView: View {
    @Environment(WindowsMode.self) private var mode
    let model: ViewerModel
    @FocusState private var focused: Bool

    var body: some View {
        let theme = mode.settings.theme
        Group {
            switch model.content {
            case .picture:
                VStack(spacing: 0) {
                    if model.isBroken { broken(theme) } else { Picture(file: model.file).id(model.file) }
                    HStack(spacing: 6) {
                        ToolButton("chevron.left", "이전 그림") { model.step(-1) }
                        ToolButton("chevron.right", "다음 그림") { model.step(1) }
                        Spacer()
                        ToolButton("folder", "폴더 열기") { mode.openExplorer(model.file.deletingLastPathComponent()) }
                        ToolButton("trash", "맥 휴지통으로 옮기기") { remove() }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 40)
                }
                .focusable()
                .focusEffectDisabled()
                .focused($focused)
                .onAppear { focused = true }
                .onKeyPress { press in
                    switch press.key {
                    case .leftArrow: model.step(-1)
                    case .rightArrow, .space: model.step(1)
                    case .deleteForward: remove()
                    case _ where press.isDelete && press.modifiers.contains(.command): remove()
                    default: return .ignored
                    }
                    return .handled
                }
            case _ where model.isBroken: broken(theme)
            case .document: Document(document: model.document) { mode.openPage($0) }
            case .media: Player(player: model.player)
            }
        }
        .background(theme.layer)
    }

    private func broken(_ theme: Theme) -> some View {
        VStack(spacing: 14) {
            Text("이 파일을 열 수 없습니다. 망가졌거나 맥이 모르는 형식입니다.").font(.system(size: 13)).foregroundStyle(theme.secondary)
            Button("윈도우 프로그램으로 열기") { mode.openInWindows(model.file) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func remove() {
        let old = model.file
        model.step(1)
        mode.trash([old])
        if model.file == old { mode.shellWindows.first { if case .viewer(let m) = $0.kind { m === model } else { false } }?.close() }
    }
}

/// 창에 맞춰 보여 주고, 두 손가락으로 벌리거나 두 번 누르면 커진다. 움직이는 gif도 움직인다.
private struct Picture: NSViewRepresentable {
    let file: URL

    final class Scroll: NSScrollView {
        override func layout() {
            super.layout()
            if magnification == 1 { documentView?.frame = NSRect(origin: .zero, size: contentSize) }
        }
        override func mouseDown(with event: NSEvent) {
            guard event.clickCount == 2 else { return super.mouseDown(with: event) }
            animator().setMagnification(magnification > 1 ? 1 : 3, centeredAt: documentView?.convert(event.locationInWindow, from: nil) ?? .zero)
        }
    }

    func makeNSView(context: Context) -> Scroll {
        let scroll = Scroll(), view = NSImageView()
        scroll.drawsBackground = false
        scroll.allowsMagnification = true
        scroll.minMagnification = 1
        scroll.maxMagnification = 12
        view.imageScaling = .scaleProportionallyDown
        view.animates = true
        view.image = NSImage(contentsOf: file)
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: Scroll, context: Context) {}
}

private struct Document: NSViewRepresentable {
    let document: PDFDocument?
    let openPage: (URL) -> Void
    func makeNSView(context: Context) -> LinkedPDFView {
        let view = LinkedPDFView(frame: .zero)
        view.openPage = openPage
        view.autoScales = true
        view.document = document
        return view
    }
    func updateNSView(_ view: LinkedPDFView, context: Context) {}
}

private struct Player: NSViewRepresentable {
    let player: AVPlayer?
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.player = player
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) { view.player = player }
}

/// 탐색기와 바탕화면에 보이는 작은 그림. 만드는 일은 맥의 훑어보기가 다른 프로세스에서 한다.
struct Thumbnail: View {
    let item: BottleFiles.Item
    let size: CGFloat
    @State private var image: NSImage?
    private static let made: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 400
        return cache
    }()

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFit() }
            else { Image(systemName: "photo").resizable().scaledToFit().foregroundStyle(.secondary).padding(size * 0.1) }
        }
        .frame(width: size, height: size)
        .task(id: key) {
            if let ready = Self.made.object(forKey: key) { image = ready; return }
            let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 64, height: 64), scale: 2, representationTypes: .thumbnail)
            guard let made = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage else { return }
            Self.made.setObject(made, forKey: key)
            image = made
        }
    }

    private var key: NSString { "\(item.id)|\(item.modified.timeIntervalSince1970)|\(item.size)" as NSString }
}
