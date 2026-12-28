import Foundation

/// Wine 프로그램의 글꼴과 색을 윈도우 11의 밝은 화면에 가깝게 맞춘다.
/// Wine 기본값은 윈도우 2000 시절의 색과 각진 Tahoma 글꼴이다. 글꼴 파일은 넣지 않고 맥에 있는 것으로 잇는다.
enum WindowsLook {
    /// 내용을 바꾸면 올린다. 보틀마다 한 번만 적용한다.
    static let version = 1

    private static var font: String {
        // LOGFONTW: 높이 -12(9포인트), 굵기 400, 한글 문자 집합(129), ClearType(5)
        var bytes = [Int32(-12), 0, 0, 0, 400].flatMap { v in withUnsafeBytes(of: v.littleEndian) { Array($0) } }
        bytes += [0, 0, 0, 129, 0, 0, 5, 0]
        var face = Array("Malgun Gothic".utf16).flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] }
        face += Array(repeating: 0, count: 64 - face.count)
        return "hex:" + (bytes + face).map { String(format: "%02x", $0) }.joined(separator: ",")
    }

    static var registryFile: String {
        let fonts = ["CaptionFont", "SmCaptionFont", "MenuFont", "StatusFont", "MessageFont", "IconFont"]
        let faces = ["Segoe UI", "Segoe UI Variable", "Tahoma", "MS Shell Dlg", "MS Shell Dlg 2", "Microsoft Sans Serif", "MS Sans Serif"]
        let colors = [
            ("ActiveTitle", "243 243 243"), ("GradientActiveTitle", "243 243 243"), ("TitleText", "0 0 0"),
            ("InactiveTitle", "249 249 249"), ("GradientInactiveTitle", "249 249 249"), ("InactiveTitleText", "120 120 120"),
            ("ButtonFace", "243 243 243"), ("ButtonLight", "243 243 243"), ("ButtonShadow", "200 200 200"),
            ("ButtonDkShadow", "180 180 180"), ("Menu", "249 249 249"), ("MenuBar", "249 249 249"), ("MenuHilight", "230 230 230"),
            ("Hilight", "0 103 192"), ("HilightText", "255 255 255"), ("GrayText", "140 140 140"),
            ("AppWorkSpace", "243 243 243"), ("InfoWindow", "249 249 249"), ("Background", "0 90 158"),
        ]
        return """
        Windows Registry Editor Version 5.00

        [HKEY_CURRENT_USER\\Control Panel\\Desktop\\WindowMetrics]
        \(fonts.map { "\"\($0)\"=\(font)" }.joined(separator: "\n"))
        "MenuHeight"="24"

        [HKEY_CURRENT_USER\\Control Panel\\Desktop]
        "FontSmoothing"="2"
        "FontSmoothingType"=dword:00000001

        [HKEY_CURRENT_USER\\Software\\Wine\\Fonts\\Replacements]
        \(faces.map { "\"\($0)\"=\"Apple SD Gothic Neo\"" }.joined(separator: "\n"))

        [HKEY_LOCAL_MACHINE\\Software\\Microsoft\\Windows NT\\CurrentVersion\\FontSubstitutes]
        "MS Shell Dlg"="Malgun Gothic"
        "MS Shell Dlg 2"="Malgun Gothic"

        [HKEY_CURRENT_USER\\Control Panel\\Colors]
        \(colors.map { "\"\($0.0)\"=\"\($0.1)\"" }.joined(separator: "\n"))

        """.replacingOccurrences(of: "\n", with: "\r\n")
    }
}

extension WineRunner {
    private var lookMarker: URL { bottle.directory.appending(path: "look-version") }

    /// 아직 적용하지 않은 보틀에만 모양 설정을 넣는다. 그 뒤에 연 프로그램부터 보인다.
    public func applyWindowsLook() throws {
        guard (try? String(contentsOf: lookMarker, encoding: .utf8)) != "\(WindowsLook.version)" else { return }
        try importRegistry(WindowsLook.registryFile, name: "윈도우 모양 맞추기")
        try Data("\(WindowsLook.version)".utf8).write(to: lookMarker, options: .atomic)
    }
}
