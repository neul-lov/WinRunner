import Darwin
import Foundation
import Testing
@testable import Core

private let steam = "C:\\Program Files (x86)\\Steam\\steamapps\\common\\"

@Test func 스팀_게임만_알아보고_이름을_읽는다() throws {
    let place = SteamLibrary.place(of: steam + "BlueArchive\\BlueArchive.exe")
    #expect(place?.steamapps == "C:\\Program Files (x86)\\Steam\\steamapps" && place?.game == "BlueArchive")
    #expect(SteamLibrary.place(of: steam + "Counter-Strike Global Offensive\\game\\bin\\win64\\cs2.exe")?.game == "Counter-Strike Global Offensive")
    for other in [steam + "BlueArchive\\UnityCrashHandler64.exe", steam + "BlueArchive\\x\\grap-core64.aes", steam + "a.exe",
                  "C:\\Program Files (x86)\\Steam\\steam.exe", "C:\\windows\\notepad.exe"] {
        #expect(SteamLibrary.place(of: other) == nil, "\(other)")
    }
    let root = FileManager.default.temporaryDirectory.appending(path: "winrunner-test-\(UUID().uuidString)").resolvingSymlinksInPath()
    defer { try? FileManager.default.removeItem(at: root) }
    let bottle = Bottle(config: BottleConfig(id: "b", name: "b", createdAt: Date(), engineID: "e", engineVersion: "1"), directory: root)
    let folder = bottle.prefix.appending(path: "drive_c/Program Files (x86)/Steam/steamapps")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("\"AppState\"\n{\n\t\"appid\"\t\t\"1\"\n\t\"name\"\t\t\"Blue Archive\"\n\t\"installdir\"\t\t\"BlueArchive\"\n}".utf8)
        .write(to: folder.appending(path: "appmanifest_1.acf"))
    let files = BottleFiles(bottle: bottle)
    #expect(SteamLibrary.games(steamapps: place!.steamapps, files: files) == [SteamGame(id: "1", name: "Blue Archive", folder: "BlueArchive")])
    #expect(SteamLibrary.games(steamapps: "D:\\x", files: files).isEmpty)
    #expect(SteamLibrary.cover(of: "1", files: files) == nil)
    let cache = bottle.prefix.appending(path: "drive_c/Program Files (x86)/Steam/appcache/librarycache/1")
    for file in ["ab12.jpg", "cd/library_hero.jpg", "ef/library_600x900_koreana.jpg"] {
        let url = cache.appending(path: file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
    }
    #expect(SteamLibrary.cover(of: "1", files: files)
        == "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/1/ef/library_600x900_koreana.jpg")
}

@Test func 디스코드에_게임_이름과_시간만_보내고_끝나면_끊는다() async throws {
    // 소켓 경로는 104바이트를 넘을 수 없다.
    let folder = "/tmp/wr-\(UUID().uuidString.prefix(8))"
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: folder) }
    let game = RunningGame(name: "Blue Archive", pid: 7, start: Date(timeIntervalSince1970: 1000), cover: "https://x/y.jpg")
    #expect(!DiscordLink(folder: folder).show(game, app: "42")) // 디스코드가 꺼져 있을 때

    let server = socket(AF_UNIX, SOCK_STREAM, 0)
    defer { close(server) }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: (folder + "/discord-ipc-0").utf8) }
    let bound = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    try #require(bound == 0 && listen(server, 4) == 0)
    let discord = Task.detached { () -> [Data] in
        let client = accept(server, nil, nil)
        defer { close(client) }
        var messages: [Data] = []
        while true {
            var head = [UInt8](repeating: 0, count: 8)
            guard recv(client, &head, 8, MSG_WAITALL) == 8 else { return messages } // 연결이 끊겼다.
            var body = [UInt8](repeating: 0, count: Int(head[4]) | Int(head[5]) << 8)
            recv(client, &body, body.count, MSG_WAITALL)
            messages.append(Data(body))
            let ping = [UInt8](DiscordLink.frame(3, Data("{}".utf8)))
            if messages.count == 2 { send(client, ping, ping.count, 0) }
            let answer = [UInt8](DiscordLink.frame(1, Data((messages.count == 1 ? #"{"evt":"READY"}"# : #"{"evt":null,"data":{"name":"내 앱"}}"#).utf8)))
            if messages.count != 3 { send(client, answer, answer.count, 0) }
        }
    }
    let link = DiscordLink(folder: folder)
    #expect(link.show(game, app: "42") && link.show(game, app: "42")) // 같은 것을 두 번 보내지 않는다.
    #expect(link.show(nil, app: "42"))
    let messages = await discord.value
    try #require(messages.count == 4) // 인사, 게임, 안부에 대한 답, 이름을 바꿔 주지 않아 다시 보낸 게임
    let hello = try #require(try JSONSerialization.jsonObject(with: messages[0]) as? NSDictionary)
    #expect(hello == ["v": 1, "client_id": "42"])
    let sent = try #require(try JSONSerialization.jsonObject(with: messages[1]) as? [String: Any])
    #expect(sent["args"] as? NSDictionary == ["pid": 7, "activity": ["type": 0, "name": "Blue Archive", "timestamps": ["start": 1000], "assets": ["large_image": "https://x/y.jpg"]]])
    let again = try #require(try JSONSerialization.jsonObject(with: messages[3]) as? [String: Any])
    #expect(again["args"] as? NSDictionary == ["pid": 7, "activity": ["type": 0, "details": "Blue Archive", "status_display_type": 2, "timestamps": ["start": 1000], "assets": ["large_image": "https://x/y.jpg"]]])
}
