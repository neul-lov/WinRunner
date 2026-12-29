import Foundation

/// 게임마다 고르는 "화면 선명하게 키우기"(MetalFX). 엔진은 모든 게임에 켜 두고, 끈 게임만 실행 파일 이름으로 뺀다.
/// DXMT는 260자가 넘는 DXMT_CONFIG를 통째로 무시하고 엔진의 값이 이미 240자쯤이라, 끈 게임은 파일에 적는다. 게임은 켜질 때 이 파일을 읽는다.
public enum GameGraphics {
    static let key = "shell.upscaleOff"
    /// 처음부터 꺼 두는 게임. 팜 술(PUKEY GODDESS SHOT TRICK)은 끄면 그래픽 일이 약 27% 줄고 그림은 거의 같다.
    static let initial = ["4150720": ["PUKEY_GODDESS_SHOT_TRICK-Win64-Shipping.exe"]]

    /// 꺼 둔 게임의 번호와 실행 파일 이름
    public static func off(in store: UserDefaults = .standard) -> [SteamGame.ID: [String]] {
        store.dictionary(forKey: key) as? [String: [String]] ?? initial
    }

    public static func save(_ off: [SteamGame.ID: [String]], in store: UserDefaults = .standard) { store.set(off, forKey: key) }

    static let file = "drive_c/winrunner/game-graphics.conf"
    static let windowsPath = "C:\\winrunner\\game-graphics.conf"

    /// 꺼 둔 게임만 적은 DXMT 설정 파일. 다른 게임은 엔진의 설정을 그대로 쓴다.
    static func config(off: [SteamGame.ID: [String]]) -> String {
        Set(off.values.joined()).filter { !$0.isEmpty && !$0.contains(where: { "[]".contains($0) || $0.isNewline }) }.sorted()
            .map { "[\($0)]\nd3d11.metalSpatialUpscaleFactor=1\n" }.joined()
    }
}

extension Engine {
    /// 게임 화면을 두 배로 키우는 엔진인지
    public var upscales: Bool { manifest.environment?["DXMT_METALFX_SPATIAL_SWAPCHAIN"] == "1" }
}

extension WineRunner {
    /// 앱의 설정을 게임이 읽는 파일에 적는다. 윈도우에서 도는 것을 켤 때와 설정을 바꿀 때 부른다.
    public func writeGameGraphics(off: [SteamGame.ID: [String]] = GameGraphics.off()) {
        guard engine.upscales else { return }
        let url = bottle.prefix.appending(path: GameGraphics.file), new = Data(GameGraphics.config(off: off).utf8)
        guard BottleFiles(bottle: bottle).contains(url.deletingLastPathComponent()), (try? Data(contentsOf: url)) != new else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? new.write(to: url, options: .atomic)
    }

    /// 게임 폴더에 있는 실행 파일의 이름
    public func programs(of game: SteamGame) -> [String] {
        guard let folder = BottleFiles(bottle: bottle).folder(at: "C:\\Program Files (x86)\\Steam\\steamapps\\common\\" + game.folder),
              let found = FileManager.default.enumerator(atPath: folder.path) else { return [] }
        let names = found.compactMap { $0 as? String }.filter { $0.lowercased().hasSuffix(".exe") }.compactMap { $0.split(separator: "/").last.map(String.init) }
        return Set(names).sorted()
    }
}
