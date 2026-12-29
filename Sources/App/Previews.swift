import AppKit
import Core

/// 창 전환 화면에 넣을 창 그림을 모은다.
///
/// 맥은 화면 기록 권한이 없는 앱에 다른 앱의 창 그림을 주지 않지만, 자기 창은 언제나 찍을 수 있다. 그래서 Wine 프로그램이
/// 저마다 자기 창을 찍어 보틀 안의 폴더에 넣고(engine/winemac-previews.patch), 이 앱은 읽는 대로 지운다. 최소화한 창도 찍힌다.
@MainActor
struct Previews {
    private let folder: URL

    init(bottle: Bottle) {
        folder = bottle.prefix.appending(path: "winrunner-previews", directoryHint: .isDirectory)
    }

    /// 예전 엔진으로 켠 프로그램은 답하지 않는다. 그 창은 아이콘으로 나온다.
    func ask() {
        clear()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        ModeSignal.askForPreviews()
    }

    /// 새로 온 그림. 파일 이름이 윈도우의 창 번호다.
    func take() -> [Int: NSImage] {
        var found: [Int: NSImage] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasSuffix(".png") {
            let url = folder.appending(path: name)
            if let window = Int(name.dropLast(4)), let data = try? Data(contentsOf: url), let image = NSImage(data: data) { found[window] = image }
            try? FileManager.default.removeItem(at: url)
        }
        return found
    }

    func clear() { try? FileManager.default.removeItem(at: folder) }

    /// 미리보기에서는 카드에 제목이 따로 나오므로 창의 제목 줄은 뺀다.
    static let titleBar: CGFloat = 32

    /// 이 앱의 창을 찍는다. 화면에서 뺀 창까지 찍는 공개된 함수가 없어 시스템 안의 것을 쓴다. 없으면 nil이고 아이콘이 나온다.
    static func capture(_ window: NSWindow) -> NSImage? {
        typealias Connection = @convention(c) () -> Int32
        typealias Capture = @convention(c) (Int32, UnsafePointer<UInt32>, UInt32, UInt32) -> Unmanaged<CFArray>?
        let any = UnsafeMutableRawPointer(bitPattern: -2)
        guard window.windowNumber > 0, let connection = dlsym(any, "CGSMainConnectionID"), let capture = dlsym(any, "CGSHWCaptureWindowList") else { return nil }
        var number = UInt32(window.windowNumber)
        let images = unsafeBitCast(capture, to: Capture.self)(unsafeBitCast(connection, to: Connection.self)(), &number, 1, 1 << 11 | 1 << 8)?.takeRetainedValue()
        guard let image = (images as? [CGImage])?.first else { return nil }
        let top = titleBar * CGFloat(image.height) / window.frame.height
        guard let content = image.cropping(to: CGRect(x: 0, y: top, width: CGFloat(image.width), height: CGFloat(image.height) - top)) else { return nil }
        // 원래 크기로 두면 창 하나에 십여 MB를 쓴다. 카드에 필요한 만큼만 남긴다.
        let shrink = min(1, 800 / CGFloat(content.width), 400 / CGFloat(content.height))
        let size = CGSize(width: (CGFloat(content.width) * shrink).rounded(), height: (CGFloat(content.height) * shrink).rounded())
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(content, in: CGRect(origin: .zero, size: size))
        return context.makeImage().map { NSImage(cgImage: $0, size: size) }
    }
}
