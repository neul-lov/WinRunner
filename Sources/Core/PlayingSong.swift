import Foundation

/// 유튜브에서 지금 듣는 것
public struct PlayingSong: Equatable, Sendable {
    public var title: String
    public var artist: String?
    public var image: String?
    public var start: Date
    /// 생방송에는 끝이 없다.
    public var end: Date?
    var isMusic: Bool
}

/// 브라우저의 스크립트(browser/youtube-music.user.js)가 보내는 소식
struct SongReport: Decodable {
    var key: String
    var tab: String
    var playing: Bool
    var title: String?
    var artist: String?
    var image: String?
    var position: Double?
    var duration: Double?
    var rate: Double?
    var music: Bool?

    func song(now: Date) -> PlayingSong? {
        guard playing, let title = Self.clean(title), let position, position.isFinite, (0...1e7).contains(position) else { return nil }
        let rate = max(rate ?? 1, 0.1), start = now - position / rate
        let length = duration ?? 0
        // 유튜브가 저절로 만든 채널은 '가수 - Topic'이다.
        let artist = Self.clean(artist.map { $0.hasSuffix(" - Topic") ? String($0.dropLast(8)) : $0 })
        return PlayingSong(title: title, artist: artist, image: image.flatMap(Self.picture), start: start,
                           end: length > 0 && length < 1e7 ? start + length / rate : nil, isMusic: music == true)
    }

    /// 디스코드는 2~128자만 받는다.
    private static func clean(_ text: String?) -> String? {
        guard var text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        while text.utf16.count > 128 { text.removeLast() }
        return text.utf16.count < 2 ? text + "\u{200B}" : text
    }

    /// 유튜브의 공개 그림 주소만 넘긴다.
    private static func picture(_ address: String) -> String? {
        guard address.utf8.count <= 300, let url = URL(string: address), url.scheme == "https", let host = url.host(),
              host == "i.ytimg.com" || host.hasSuffix(".googleusercontent.com") else { return nil }
        return address
    }
}

/// 탭마다 듣는 것을 모아 하나를 고른다.
struct SongBoard {
    /// 탭을 닫거나 맥이 잠들면 끝났다는 소식이 오지 않을 수 있다. 스크립트는 듣는 동안 15초마다 소식을 보낸다.
    static let patience: TimeInterval = 40
    private var tabs: [String: (song: PlayingSong, began: Date, seen: Date)] = [:]

    mutating func receive(_ report: SongReport, now: Date) {
        guard var song = report.song(now: now) else { tabs[report.tab] = nil; return }
        let old = tabs[report.tab]
        // 소식이 오가는 시간 때문에 시작한 때가 조금씩 흔들린다. 건너뛴 것이 아니면 전의 값을 그대로 둔다.
        if let old, abs(old.song.start.timeIntervalSince(song.start)) < 2,
           abs((old.song.end ?? .distantPast).timeIntervalSince(song.end ?? .distantPast)) < 2 {
            (song.start, song.end) = (old.song.start, old.song.end)
        }
        guard old != nil || tabs.count < 50 else { return }
        tabs[report.tab] = (song, old?.began ?? now, now)
    }

    /// 여러 탭에서 들으면 나중에 튼 것
    mutating func current(now: Date, videos: Bool) -> PlayingSong? {
        tabs = tabs.filter { now.timeIntervalSince($0.value.seen) < Self.patience }
        return tabs.values.filter { videos || $0.song.isMusic }.max { $0.began < $1.began }?.song
    }
}
