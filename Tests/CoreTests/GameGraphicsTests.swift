@testable import Core
import Foundation
import Testing

private let engineConfig = "[BlueArchive.exe];d3d11.preferredMaxFrameRate=60;[cs2.exe];d3d11.asyncPipelines=True"

@Test func 화면_키우기를_끈_게임만_엔진_설정_뒤에_붙는다() {
    #expect(GameGraphics.config(engineConfig, off: [:]) == engineConfig)
    #expect(GameGraphics.config(nil, off: [:]) == nil)
    #expect(GameGraphics.config(engineConfig, off: ["1": ["b.exe", "a b.exe"]])
        == engineConfig + ";[a b.exe];d3d11.metalSpatialUpscaleFactor=1;[b.exe];d3d11.metalSpatialUpscaleFactor=1")
    // 다른 설정으로 읽힐 수 있는 이름은 넣지 않는다.
    #expect(GameGraphics.config(engineConfig, off: ["1": ["a];d3d11.x=1;[b.exe", "\n.exe", ""]]) == engineConfig)
}

@Test func 팜_술은_처음부터_꺼져_있고_다시_켜면_남는다() throws {
    let name = "winrunner-test-\(UUID().uuidString)"
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    #expect(GameGraphics.off(in: store)["4150720"] == ["PUKEY_GODDESS_SHOT_TRICK-Win64-Shipping.exe"])
    GameGraphics.save([:], in: store)
    #expect(GameGraphics.off(in: store).isEmpty)
}

@Test func 화면을_키우지_않는_엔진의_설정은_건드리지_않는다() {
    func env(_ values: [String: String]) -> String? {
        let m = EngineManifest(id: "e", name: "e", version: "1", cpuMode: .rosetta, supports32Bit: true, directXVersions: [],
                               winePath: "w", wineserverPath: "s", environment: values)
        let bottle = Bottle(config: BottleConfig(id: "b", name: "b", createdAt: Date(), engineID: "e", engineVersion: "1"), directory: URL(filePath: "/tmp/b"))
        return WineRunner(workspace: Workspace(root: URL(filePath: "/tmp")), bottle: bottle,
                          engine: Engine(manifest: m, directory: URL(filePath: "/tmp/e"))).environment(base: [:])["DXMT_CONFIG"]
    }
    #expect(env(["DXMT_CONFIG": engineConfig]) == engineConfig)
    #expect(env(["DXMT_CONFIG": engineConfig, "DXMT_METALFX_SPATIAL_SWAPCHAIN": "1"])?.hasPrefix(engineConfig + ";[") == true)
}
