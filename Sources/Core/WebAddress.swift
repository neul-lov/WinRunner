import Foundation

/// 주소 표시줄에 적은 글을 주소나 검색으로 바꾼다.
public enum WebAddress {
    /// 이 컴퓨터에서 기다리는 프로그램의 주소인지
    public static func isLoopback(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "http" && url.port != nil && ["127.0.0.1", "localhost", "::1", "[::1]"].contains(url.host()?.lowercased() ?? "")
    }

    /// 다시 열 창을 적어 둘 때 쓰는 주소. 뒤쪽(경로, ?, #)에는 로그인 정보가 들 수 있어 사이트까지만 남긴다.
    public static func site(of address: String) -> String {
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host(), !host.isEmpty, !isLoopback(url) else { return "" }
        return "\(scheme)://\(host)" + (url.port.map { ":\($0)" } ?? "") + "/"
    }

    public static func url(for text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil { return url }
        let host = text.split(separator: "/").first.map(String.init) ?? ""
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let looksLikeHost = parts.count > 1 && parts.allSatisfy { !$0.isEmpty } && !text.contains(" ") && parts.last!.contains { $0.isLetter }
        if looksLikeHost || host.hasPrefix("localhost"), let url = URL(string: "https://" + text), url.host() != nil { return url }
        return search(for: text)
    }

    /// 주소처럼 보여도('setup.exe') 언제나 검색한다.
    public static func search(for text: String) -> URL? {
        var search = URLComponents(string: "https://www.google.com/search")!
        search.queryItems = [URLQueryItem(name: "q", value: text)]
        return search.url
    }
}
