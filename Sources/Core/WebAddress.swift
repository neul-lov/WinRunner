import Foundation

/// 주소 표시줄에 적은 글을 주소나 검색으로 바꾼다.
public enum WebAddress {
    /// 이 컴퓨터에서 기다리는 프로그램의 주소인지
    public static func isLoopback(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "http" && url.port != nil && ["127.0.0.1", "localhost", "::1", "[::1]"].contains(url.host()?.lowercased() ?? "")
    }

    public static func url(for text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil { return url }
        let host = text.split(separator: "/").first.map(String.init) ?? ""
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let looksLikeHost = parts.count > 1 && parts.allSatisfy { !$0.isEmpty } && !text.contains(" ") && parts.last!.contains { $0.isLetter }
        if looksLikeHost || host.hasPrefix("localhost"), let url = URL(string: "https://" + text), url.host() != nil { return url }
        var search = URLComponents(string: "https://www.google.com/search")!
        search.queryItems = [URLQueryItem(name: "q", value: text)]
        return search.url
    }
}
