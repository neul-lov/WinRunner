/// 윈도우에 늘 있는 글꼴 가운데 맥에 없는 것을 비슷한 맥 글꼴로 잇는다. 글꼴 파일은 넣지 않는다.
/// 없으면 일본어나 중국어가 네모로 나오거나, 크롬 기반 프로그램의 글자가 엉뚱한 글꼴로 나온다.
enum MoreFonts {
    static let replacements: [(windows: [String], mac: String)] = [
        (["Segoe UI Light", "Segoe UI Semilight", "Segoe UI Semibold", "Segoe UI Black"], "Apple SD Gothic Neo"),
        (["Segoe UI Symbol", "Segoe MDL2 Assets", "Segoe Fluent Icons"], "Apple Symbols"),
        (["Segoe UI Emoji"], "Twemoji Mozilla"),
        (["Cascadia Mono", "Cascadia Code", "Lucida Sans Typewriter"], "Menlo"),
        (["Cambria", "Constantia"], "Times New Roman"),
        (["MS Gothic", "MS PGothic", "MS UI Gothic", "Meiryo", "Meiryo UI", "Yu Gothic", "Yu Gothic UI",
          "Yu Gothic Light", "Yu Gothic Medium"], "Hiragino Sans"),
        (["MS Mincho", "MS PMincho", "Yu Mincho"], "Hiragino Mincho ProN"),
        (["SimHei", "Microsoft YaHei", "Microsoft YaHei UI", "DengXian"], "Hiragino Sans GB"),
        (["SimSun", "NSimSun", "FangSong", "KaiTi"], "Songti SC"),
        (["Microsoft JhengHei", "Microsoft JhengHei UI", "MingLiU", "PMingLiU"], "Heiti TC"),
        // Wine의 DirectWrite는 글꼴에 없는 글자를 아래 이름의 글꼴에서 찾는다.
        (["Noto Sans CJK KR"], "Apple SD Gothic Neo"), (["Noto Sans CJK JP"], "Hiragino Sans"),
        (["Noto Sans CJK SC"], "Hiragino Sans GB"), (["Noto Sans CJK TC"], "Heiti TC"),
        (["Noto Sans Symbols", "Noto Sans Symbols2"], "Apple Symbols"),
        (["Noto Sans"], "Arial"), (["Noto Sans Hebrew"], "Arial"), (["Noto Sans Arabic"], "Geeza Pro"),
        (["Noto Sans Thai"], "Thonburi"), (["Noto Sans Devanagari"], "Kohinoor Devanagari"),
    ]

    /// Wine은 이 글꼴들의 위치를 z: 드라이브나 윈도우에 없는 꼴로 적어, 크롬 기반 프로그램이 Arial 보통체 대신 기울임꼴을 쓰고
    /// WPF 프로그램이 죽는다. KoreanFonts가 만든 링크를 지나는 경로로 바로잡는다.
    private static let files = [("Arial", "arial.ttf"), ("Arial Unicode MS", "ARIALUNI.TTF"),
                                ("Marlett", "marlett.ttf"), ("Symbol", "symbol.ttf"),
                                // 맥의 이모지는 윈도우 프로그램이 읽지 못하는 방식이라 네모가 된다. 엔진에 든 것을 쓴다(engine/fonts).
                                ("Twemoji Mozilla", "TwemojiMozilla.ttf")]

    static var registry: String {
        let paths = files.map { "\"\($0.0) (TrueType)\"=\"C:\\\\windows\\\\Fonts\\\\\($0.1)\"" }.joined(separator: "\n")
        return """
        [HKEY_CURRENT_USER\\Software\\Wine\\Fonts\\Replacements]
        \(replacements.flatMap { entry in entry.windows.map { "\"\($0)\"=\"\(entry.mac)\"" } }.joined(separator: "\n"))

        [HKEY_LOCAL_MACHINE\\Software\\Microsoft\\Windows NT\\CurrentVersion\\Fonts]
        \(paths)

        [HKEY_LOCAL_MACHINE\\Software\\Microsoft\\Windows\\CurrentVersion\\Fonts]
        \(paths)
        """
    }
}
