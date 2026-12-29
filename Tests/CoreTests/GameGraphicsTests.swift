@testable import Core
import Foundation
import Testing

private let engineConfig = "[BlueArchive.exe];d3d11.preferredMaxFrameRate=60;[cs2.exe];d3d11.asyncPipelines=True"

@Test func 화면_키우기를_끈_게임만_파일에_적는다() {
    #expect(GameGraphics.config(off: [:]) == "")
    #expect(GameGraphics.config(off: ["1": ["b.exe", "a b.exe"]])
        == "[a b.exe]\nd3d11.metalSpatialUpscaleFactor=1\n[b.exe]\nd3d11.metalSpatialUpscaleFactor=1\n")
    // 다른 설정으로 읽힐 수 있는 이름은 적지 않는다.
    #expect(GameGraphics.config(off: ["1": ["a]\nd3d11.x=1\n[b.exe", "\n.exe", ""]]) == "")
}

@Test func 팜_술은_처음부터_꺼져_있고_다시_켜면_남는다() throws {
    let name = "winrunner-test-\(UUID().uuidString)"
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    #expect(GameGraphics.off(in: store)["4150720"] == ["PUKEY_GODDESS_SHOT_TRICK-Win64-Shipping.exe"])
    GameGraphics.save([:], in: store)
    #expect(GameGraphics.off(in: store).isEmpty)
}

@Test func 엔진의_설정은_그대로_두고_파일의_자리만_알려_준다() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "winrunner-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    func runner(_ values: [String: String]) -> WineRunner {
        let m = EngineManifest(id: "e", name: "e", version: "1", cpuMode: .rosetta, supports32Bit: true, directXVersions: [],
                               winePath: "w", wineserverPath: "s", environment: values)
        let bottle = Bottle(config: BottleConfig(id: "b", name: "b", createdAt: Date(), engineID: "e", engineVersion: "1"), directory: folder)
        return WineRunner(workspace: Workspace(root: folder), bottle: bottle, engine: Engine(manifest: m, directory: folder))
    }
    let plain = runner(["DXMT_CONFIG": engineConfig])
    try FileManager.default.createDirectory(at: plain.bottle.prefix.appending(path: "drive_c/winrunner"), withIntermediateDirectories: true)
    let file = plain.bottle.prefix.appending(path: GameGraphics.file)
    plain.writeGameGraphics(off: ["1": ["a.exe"]])
    #expect(!FileManager.default.fileExists(atPath: file.path))
    #expect(plain.environment(base: [:])["DXMT_CONFIG_FILE"] == nil)

    let fast = runner(["DXMT_CONFIG": engineConfig, "DXMT_METALFX_SPATIAL_SWAPCHAIN": "1"])
    #expect(fast.environment(base: [:])["DXMT_CONFIG"] == engineConfig)
    #expect(fast.environment(base: [:])["DXMT_CONFIG_FILE"] == "C:\\winrunner\\game-graphics.conf")
    fast.writeGameGraphics(off: ["1": ["a.exe"]])
    #expect(try String(contentsOf: file, encoding: .utf8) == "[a.exe]\nd3d11.metalSpatialUpscaleFactor=1\n")
    fast.writeGameGraphics(off: [:])
    #expect(try Data(contentsOf: file).isEmpty)
}
