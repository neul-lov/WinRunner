import Foundation

/// 작업 표시줄에 보일 입력 언어의 표시. 진짜 윈도우의 '한'과 'A'를 따른다.
public enum InputLetter {
    public static func of(language: String?) -> String? {
        guard let code = language?.split(whereSeparator: { "-_".contains($0) }).first?.lowercased(), !code.isEmpty else { return nil }
        return switch code {
        case "ko": "한"
        case "ja": "あ"
        case "zh": "中"
        case "en": "A"
        default: code.uppercased()
        }
    }
}
