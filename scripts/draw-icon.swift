import AppKit
// '윈도우' 아이콘을 그린다. 시작 단추와 같은 꽃잎 네 장이며 Microsoft 로고를 쓰지 않는다. 인자: 만들 .iconset 폴더
let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let side = CGFloat(points * scale)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let plate = NSRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * 0.1, dy: side * 0.1)
        NSGradient(starting: NSColor(red: 0.36, green: 0.78, blue: 1, alpha: 1), ending: NSColor(red: 0.02, green: 0.33, blue: 0.80, alpha: 1))!
            .draw(in: NSBezierPath(roundedRect: plate, xRadius: side * 0.18, yRadius: side * 0.18), angle: -60)
        NSColor.white.setFill()
        let petal = side * 0.21, gap = side * 0.035, big = petal * 0.62, small = petal * 0.16
        for (sx, sy) in [(-1.0, -1.0), (-1, 1), (1, -1), (1, 1)] {
            // 가운데에서 먼 모서리만 크게 둥글다.
            let path = NSBezierPath(), near = gap / 2, far = near + petal
            path.move(to: NSPoint(x: near + small, y: near))
            path.appendArc(from: NSPoint(x: far, y: near), to: NSPoint(x: far, y: far), radius: small)
            path.appendArc(from: NSPoint(x: far, y: far), to: NSPoint(x: near, y: far), radius: big)
            path.appendArc(from: NSPoint(x: near, y: far), to: NSPoint(x: near, y: near), radius: small)
            path.appendArc(from: NSPoint(x: near, y: near), to: NSPoint(x: far, y: near), radius: small)
            path.close()
            path.transform(using: AffineTransform(scaleByX: sx, byY: sy))
            path.transform(using: AffineTransform(translationByX: side / 2, byY: side / 2))
            path.fill()
        }
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appending(path: name))
    }
}
