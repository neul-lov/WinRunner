import Foundation

/// 윈도우 한글 글꼴(굴림, 맑은 고딕 등)이 없어 메뉴의 한글이 네모로 나오는 것을 막는다.
/// 글꼴을 복사하지 않고 맥에 있는 Apple SD 산돌고딕 Neo로 연결만 한다.
/// 굴림이 연결되면 Wine이 Tahoma 같은 화면 글꼴에 없는 한글도 굴림에서 가져온다.
enum KoreanFonts {
    private static let families = ["Gulim", "GulimChe", "Dotum", "DotumChe", "Batang", "BatangChe",
                                   "Gungsuh", "GungsuhChe", "Malgun Gothic"]

    static var registryFile: String {
        """
        Windows Registry Editor Version 5.00

        [HKEY_CURRENT_USER\\Software\\Wine\\Fonts\\Replacements]
        \(families.map { "\"\($0)\"=\"Apple SD Gothic Neo\"" }.joined(separator: "\n"))

        """.replacingOccurrences(of: "\n", with: "\r\n")
    }
}
