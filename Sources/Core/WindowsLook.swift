import Foundation

/// Wine 프로그램의 글꼴과 색을 윈도우 11의 밝은 화면에 가깝게 맞춘다.
/// Wine 기본값은 윈도우 2000 시절의 색과 각진 Tahoma 글꼴이다. 글꼴 파일은 넣지 않고 맥에 있는 것으로 잇는다.
enum WindowsLook {
    /// 내용을 바꾸면 올린다. 보틀마다 한 번만 적용한다.
    static let version = 7

    private static var font: String {
        // LOGFONTW: 높이 -12(9포인트), 굵기 400, 한글 문자 집합(129), ClearType(5)
        var bytes = [Int32(-12), 0, 0, 0, 400].flatMap { v in withUnsafeBytes(of: v.littleEndian) { Array($0) } }
        bytes += [0, 0, 0, 129, 0, 0, 5, 0]
        var face = Array("Malgun Gothic".utf16).flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] }
        face += Array(repeating: 0, count: 64 - face.count)
        return "hex:" + (bytes + face).map { String(format: "%02x", $0) }.joined(separator: ",")
    }

    /// 한글이 없는 맥 글꼴에서 한글만 Apple SD 산돌고딕 Neo로 가져온다. 없으면 메모장과 설치 화면의 한글이 네모로 나온다.
    private static let fontsWithoutKorean = ["Tahoma", "Microsoft Sans Serif", "Arial", "Arial Black", "Comic Sans MS", "Courier New", "Georgia", "Impact",
                                             "Times New Roman", "Trebuchet MS", "Verdana", "Menlo", "Consolas", "Lucida Console"]

    // 글꼴 이름은 맥 언어에 따라 달라져서 파일 이름만 쓴다. REG_MULTI_SZ라 0 두 개로 끝난다.
    private static let koreanLink = "hex(7):" + "AppleSDGothicNeo.ttc\0\0".utf16
        .flatMap { [$0 & 255, $0 >> 8] }.map { String(format: "%02x", $0) }.joined(separator: ",")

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
        "Consolas"="Menlo"
        "Lucida Console"="Menlo"

        \(MoreFonts.registry)

        ; WPF가 그래픽 카드로 그리면 창이 검게 나온다. 윈도우가 정식으로 지원하는 설정으로 직접 그리게 한다.
        [HKEY_CURRENT_USER\\Software\\Microsoft\\Avalon.Graphics]
        "DisableHWAcceleration"=dword:00000001

        ; WebView2로 화면을 그리는 프로그램은 윈도우 8부터 DirectComposition을 쓰는데 Wine에는 없어서 창이 검게 나온다.
        ; 윈도우 7이라고 알려 주면 창에 바로 그린다. 이 한 파일에만 적용된다.
        [HKEY_CURRENT_USER\\Software\\Wine\\AppDefaults\\msedgewebview2.exe]
        "Version"="win7"

        [HKEY_LOCAL_MACHINE\\Software\\Microsoft\\Windows NT\\CurrentVersion\\FontLink\\SystemLink]
        \(fontsWithoutKorean.map { "\"\($0)\"=\(koreanLink)" }.joined(separator: "\n"))

        ; 오류로 멈춘 프로그램을 붙잡아 두지 않고 바로 끝낸다. 붙잡아 두면 닫히지 않는 창이 남는다.
        [HKEY_CURRENT_USER\\Software\\Wine\\WineDbg]
        "ShowCrashDialog"=dword:00000000

        ; 프로그램이 인터넷 주소를 열면 맥의 브라우저 대신 이 앱의 인터넷 창이 받는다. WebLinks가 읽는다.
        [HKEY_CURRENT_USER\\Software\\Wine\\WineBrowser]
        "Browsers"="\(WebLinks.receiver.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))"

        [HKEY_CURRENT_USER\\Software\\Microsoft\\Notepad]
        "lfFaceName"="Malgun Gothic"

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

    /// 레지스트리에 등록한 Gecko의 판. 엔진이 바뀌면 파일의 자리도 달라지므로 다시 등록해야 옛 인터넷 화면이 나온다.
    private var geckoMarker: URL { bottle.directory.appending(path: "gecko-version") }

    /// 아직 적용하지 않은 보틀에만 모양 설정을 넣는다. 그 뒤에 연 프로그램부터 보인다.
    public func applyWindowsLook() throws {
        try applyLook()
        let gecko = SharedRuntimes.registry(engine: engine.sharedData, prefix: bottle.prefix)
        guard !gecko.isEmpty, (try? String(contentsOf: geckoMarker, encoding: .utf8)) != gecko else { return }
        try prepare()
        try importRegistry("Windows Registry Editor Version 5.00\r\n\r\n" + gecko.replacingOccurrences(of: "\n", with: "\r\n"), name: "인터넷 부품 등록")
        try Data(gecko.utf8).write(to: geckoMarker, options: .atomic)
    }

    private func applyLook() throws {
        guard (try? String(contentsOf: lookMarker, encoding: .utf8)) != "\(WindowsLook.version)" else { return }
        try prepare()
        try importRegistry(WindowsLook.registryFile, name: "윈도우 모양 맞추기")
        try Data("\(WindowsLook.version)".utf8).write(to: lookMarker, options: .atomic)
    }
}
