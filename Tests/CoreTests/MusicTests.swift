import Darwin
import Foundation
import Testing
@testable import Core

private func report(_ tab: String = "a", playing: Bool = true, title: String = "봄날", artist: String = "BTS - Topic", position: Double = 30, duration: Double = 200,
                    rate: Double = 1, music: Bool = true, image: String = "https://i.ytimg.com/vi/abcdefghijk/mqdefault.jpg") -> SongReport {
    SongReport(key: "k", tab: tab, playing: playing, title: title, artist: artist, image: image, position: position, duration: duration, rate: rate, music: music)
}

private let now = Date(timeIntervalSince1970: 10_000)

@Test func 노래의_시작과_끝을_재생_위치에서_셈한다() throws {
    let song = try #require(report().song(now: now))
    #expect(song.title == "봄날" && song.artist == "BTS" && song.image != nil)
    #expect(song.start == now - 30 && song.end == now + 170)
    let fast = try #require(report(rate: 2).song(now: now))
    #expect(fast.start == now - 15 && fast.end == now + 85)
    #expect(try #require(report(duration: 0).song(now: now)).end == nil) // 생방송
    #expect(report(playing: false).song(now: now) == nil)
    #expect(report(title: " ").song(now: now) == nil)
    #expect(report(position: .nan).song(now: now) == nil)
    let long = try #require(report(title: String(repeating: "👨‍👩‍👧", count: 100)).song(now: now))
    #expect(long.title.utf16.count <= 128 && long.title.allSatisfy { $0 == "👨‍👩‍👧" })
    #expect(try #require(report(title: "봄").song(now: now)).title.utf16.count == 2)
    for bad in ["http://i.ytimg.com/a", "https://evil.com/i.ytimg.com", "https://i.ytimg.com.evil.com/a", "https://evilgoogleusercontent.com/a", "file:///a"] {
        #expect(try #require(report(image: bad).song(now: now)).image == nil, "\(bad)")
    }
}

@Test func 탭마다_모아_나중에_튼_노래를_고른다() throws {
    var board = SongBoard()
    func song(_ now: Date, _ videos: Bool) -> PlayingSong? { board.current(now: now, videos: videos) }
    board.receive(report(), now: now)
    let shown = board.current(now: now, videos: false), first = try #require(shown)
    board.receive(report(position: 46), now: now + 15) // 1초 흔들림은 무시한다.
    #expect(song(now + 15, false) == first)
    board.receive(report(position: 100), now: now + 16) // 건너뛰기
    #expect(song(now + 16, false)?.start == now - 84)
    board.receive(report("b", title: "다른 노래"), now: now + 17)
    board.receive(report(position: 102), now: now + 18)
    #expect(song(now + 18, false)?.title == "다른 노래")
    board.receive(report("b", playing: false), now: now + 19)
    #expect(song(now + 19, false)?.title == "봄날")
    #expect(song(now + 18 + SongBoard.patience, false) == nil) // 탭이 말없이 닫혔다.
    board.receive(report("c", music: false), now: now)
    #expect(song(now, false) == nil)
    #expect(song(now, true) != nil)
}

@Test func 요청이_다_왔을_때만_내용을_읽는다() {
    #expect(MusicPresence.body(of: Data("POST / HTTP/1.1\r\ncontent-length: 4\r\n".utf8)) == nil)
    #expect(MusicPresence.body(of: Data("POST / HTTP/1.1\r\ncontent-length: 4\r\n\r\nab".utf8)) == nil)
    #expect(MusicPresence.body(of: Data("POST / HTTP/1.1\r\nContent-Length: 4\r\n\r\nabcdef".utf8)) == Data("abcd".utf8))
    #expect(MusicPresence.body(of: Data("POST / HTTP/1.1\r\nContent-Length: -4\r\n\r\nab".utf8)) == Data())
    #expect(MusicPresence.body(of: Data("GET / HTTP/1.1\r\n\r\n".utf8)) == Data())
}

/// 가짜 디스코드. 연결마다 받은 활동을 적고, 끊기면 nil을 적는다.
private final class FakeDiscord: @unchecked Sendable {
    let folder = "/tmp/wr-\(UUID().uuidString.prefix(8))"
    private let server = socket(AF_UNIX, SOCK_STREAM, 0), lock = NSLock()
    private var list: [[String: Any]?] = []
    var seen: [[String: Any]?] { lock.withLock { list } }

    init() throws {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: (folder + "/discord-ipc-0").utf8) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        try #require(bound == 0 && listen(server, 4) == 0)
        Thread.detachNewThread { [self] in
            while case let client = accept(server, nil, nil), client >= 0 { Thread.detachNewThread { [self] in serve(client) } }
        }
    }

    private func serve(_ client: Int32) {
        while true {
            var head = [UInt8](repeating: 0, count: 8)
            guard recv(client, &head, 8, MSG_WAITALL) == 8 else { close(client); return lock.withLock { list.append(nil) } }
            var body = [UInt8](repeating: 0, count: Int(head[4]) | Int(head[5]) << 8)
            recv(client, &body, body.count, MSG_WAITALL)
            let message = try? JSONSerialization.jsonObject(with: Data(body)) as? [String: Any]
            if let args = message?["args"] as? [String: Any] { lock.withLock { list.append(args["activity"] as? [String: Any]) } }
            let answer = [UInt8](DiscordLink.frame(1, Data((head[0] == 0 ? #"{"evt":"READY"}"# : #"{"evt":null,"data":{"name":"YouTube"}}"#).utf8)))
            send(client, answer, answer.count, 0)
        }
    }

    func stop() { close(server); try? FileManager.default.removeItem(atPath: folder) }
}

@Test func 소식을_받아_디스코드에_듣는_노래를_띄우고_지운다() async throws {
    let discord = try FakeDiscord()
    defer { discord.stop() }
    let port = UInt16.random(in: 50000...60000), key = String(repeating: "k", count: 64)
    let music = MusicPresence(folder: discord.folder, port: port)
    let source = MusicPresence.Source(app: "42", key: key, videos: false)
    func post(_ body: [String: Any]) async throws -> Int {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return (try await URLSession.shared.data(for: request).1 as! HTTPURLResponse).statusCode
    }
    await music.update(source)
    try await Task.sleep(for: .milliseconds(300))
    var song: [String: Any] = ["key": key, "tab": "t", "playing": true, "music": true, "title": "봄날", "artist": "BTS", "position": 30, "duration": 200, "rate": 1,
                               "image": "https://i.ytimg.com/vi/abcdefghijk/mqdefault.jpg"]
    #expect(try await post(song.merging(["key": "x"]) { $1 }) == 403)
    #expect(try await post(["key": key]) == 403)
    await music.update(source)
    #expect(discord.seen.isEmpty)

    #expect(try await post(song) == 204)
    await music.update(source)
    await music.update(source) // 바뀐 것이 없으면 다시 보내지 않는다.
    #expect(discord.seen.count == 1)
    let first = try #require(discord.seen[0])
    #expect(first["type"] as? Int == 2 && first["name"] as? String == "YouTube" && first["details"] as? String == "봄날" && first["state"] as? String == "BTS")
    #expect(first["assets"] as? [String: String] == ["large_image": "https://i.ytimg.com/vi/abcdefghijk/mqdefault.jpg"])
    let times = try #require(first["timestamps"] as? [String: Int])
    #expect((199...201).contains(times["end"]! - times["start"]!) && abs(times["start"]! + 30 - Int(Date().timeIntervalSince1970)) <= 1)

    song["position"] = 120 // 건너뛰면 끊지 않고 바꾼다.
    #expect(try await post(song) == 204)
    await music.update(source)
    #expect(discord.seen.count == 2 && discord.seen[1] != nil)

    #expect(try await post(["key": key, "tab": "t", "playing": false]) == 204) // 일시정지
    await music.update(source)
    try await Task.sleep(for: .milliseconds(200))
    #expect(discord.seen.count == 3 && discord.seen[2] == nil)

    #expect(try await post(song) == 204)
    await music.update(source)
    await music.update(nil) // 설정에서 끄기
    try await Task.sleep(for: .milliseconds(200))
    #expect(discord.seen.count == 5 && discord.seen[4] == nil)
    await #expect(throws: (any Error).self) { _ = try await post(song) }
    await music.update(source) // 다시 켜기
    try await Task.sleep(for: .milliseconds(300))
    #expect(try await post(song) == 204)
}
