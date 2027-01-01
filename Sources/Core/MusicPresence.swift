import Foundation
import Network

/// 맥의 브라우저에서 듣는 유튜브 노래를 이 맥의 디스코드에 알린다.
/// 이 맥 안에서만 열리는 주소(127.0.0.1)로 소식을 받고, 비밀값이 맞는 것만 믿는다. 들은 것을 저장하지 않는다.
public actor MusicPresence {
    public struct Source: Equatable, Sendable {
        /// 디스코드 애플리케이션 ID
        public var app: String
        /// 스크립트에 넣은 비밀값
        public var key: String
        /// 음악이 아닌 영상도 알린다.
        public var videos: Bool

        public init(app: String, key: String, videos: Bool) { (self.app, self.key, self.videos) = (app, key, videos) }
    }

    /// browser/youtube-music.user.js와 같아야 한다.
    public static let port: UInt16 = 41733
    /// 디스코드는 20초에 다섯 번까지만 받는다. 이 간격으로 보면 마구 건너뛰어도 넘지 않는다.
    public static let interval: Duration = .seconds(4)

    private let link: DiscordLink
    private let port: NWEndpoint.Port
    private var board = SongBoard()
    private var key = ""
    private var listener: NWListener?

    public init(folder: String = NSTemporaryDirectory(), port: UInt16 = MusicPresence.port) {
        link = DiscordLink(folder: folder)
        self.port = NWEndpoint.Port(rawValue: port)!
    }

    /// 몇 초마다 부른다. nil이면 표시를 지우고 소식도 받지 않는다.
    public func update(_ source: Source?) {
        guard let source, source.key.count >= 32 else {
            listener?.cancel()
            listener = nil
            board = SongBoard()
            return link.close()
        }
        key = source.key
        if listener == nil { listen() }
        link.play(board.current(now: Date(), videos: source.videos), app: source.app)
    }

    private func listen() {
        let options = NWParameters.tcp
        options.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        options.allowLocalEndpointReuse = true
        guard let new = try? NWListener(using: options) else { return }
        new.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global(qos: .utility))
            Task { await self?.serve(connection) }
        }
        new.stateUpdateHandler = { [weak self, weak new] state in
            guard case .failed = state, let new else { return }
            Task { await self?.lost(new) } // 다음에 다시 연다.
        }
        new.start(queue: .global(qos: .utility))
        listener = new
    }

    private func lost(_ old: NWListener) {
        old.cancel()
        if listener === old { listener = nil }
    }

    private func serve(_ connection: NWConnection) async {
        let limit = Task { try await Task.sleep(for: .seconds(5)); connection.cancel() }
        defer { limit.cancel() }
        var data = Data(), body: Data?
        while body == nil, data.count < 1 << 14, let more = await Self.read(connection) {
            data += more
            body = Self.body(of: data)
        }
        let isGood = body.flatMap { try? JSONDecoder().decode(SongReport.self, from: $0) }.map(accept) ?? false
        let answer = "HTTP/1.1 \(isGood ? "204 No Content" : "403 Forbidden")\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(answer.utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func accept(_ report: SongReport) -> Bool {
        guard listener != nil, report.key == key, report.tab.utf8.count <= 64 else { return false }
        board.receive(report, now: Date())
        return true
    }

    private static func read(_ connection: NWConnection) async -> Data? {
        await withCheckedContinuation { done in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 14) { data, _, _, _ in done.resume(returning: data) }
        }
    }

    /// POST로 다 온 내용. 아직 덜 왔으면 nil
    static func body(of request: Data) -> Data? {
        guard let end = request.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: request[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        guard lines[0].hasPrefix("POST ") else { return Data() }
        let length = lines.first { $0.lowercased().hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
        let body = request[end.upperBound...]
        return body.count >= length ? Data(body.prefix(max(length, 0))) : nil
    }
}
