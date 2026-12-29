import Foundation

/// 게임마다 고르는 "화면 선명하게 키우기"(MetalFX). 엔진은 모든 게임에 켜 두고, 끈 게임만 실행 파일 이름으로 뺀다.
/// 스팀이 켤 때 받은 값을 게임에 물려주므로, 바꾼 것은 스팀을 껐다 켠 뒤부터 적용된다.
public enum GameGraphics {
    static let key = "shell.upscaleOff"
    /// 처음부터 꺼 두는 게임. 팜 술(PUKEY GODDESS SHOT TRICK)은 끄면 그래픽 일이 약 27% 줄고 그림은 거의 같다.
    static let initial = ["4150720": ["PUKEY_GODDESS_SHOT_TRICK-Win64-Shipping.exe"]]

    /// 꺼 둔 게임의 번호와 실행 파일 이름
    public static func off(in store: UserDefaults = .standard) -> [SteamGame.ID: [String]] {
        store.dictionary(forKey: key) as? [String: [String]] ?? initial
    }

    public static func save(_ off: [SteamGame.ID: [String]], in store: UserDefaults = .standard) { store.set(off, forKey: key) }

    /// 엔진의 DXMT_CONFIG 뒤에 꺼 둔 게임을 붙인다. 앞에 있는 다른 게임의 설정은 그대로 둔다.
    static func config(_ base: String?, off: [SteamGame.ID: [String]]) -> String? {
        let names = Set(off.values.joined()).filter { !$0.isEmpty && !$0.contains(where: { ";[]\"".contains($0) || $0.isNewline }) }
        guard !names.isEmpty else { return base }
        let parts = names.sorted().map { "[\($0)];d3d11.metalSpatialUpscaleFactor=1" }
        return ([base].compactMap { $0 }.filter { !$0.isEmpty } + parts).joined(separator: ";")
    }
}

extension Engine {
    /// 게임 화면을 두 배로 키우는 엔진인지
    public var upscales: Bool { manifest.environment?["DXMT_METALFX_SPATIAL_SWAPCHAIN"] == "1" }
}

extension WineRunner {
    /// 게임 폴더에 있는 실행 파일의 이름
    public func programs(of game: SteamGame) -> [String] {
        guard let folder = BottleFiles(bottle: bottle).folder(at: "C:\\Program Files (x86)\\Steam\\steamapps\\common\\" + game.folder),
              let found = FileManager.default.enumerator(atPath: folder.path) else { return [] }
        let names = found.compactMap { $0 as? String }.filter { $0.lowercased().hasSuffix(".exe") }.compactMap { $0.split(separator: "/").last.map(String.init) }
        return Set(names).sorted()
    }
}
