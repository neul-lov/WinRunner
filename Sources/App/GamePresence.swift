import Core
import Foundation

/// 윈도우에서 켜진 스팀 게임을 살펴 이 맥의 디스코드에 알린다. 게임에는 손대지 않고 켜져 있는 프로그램의 이름만 본다.
/// 맥 화면에 있을 때도 게임은 계속 돌므로 윈도우 모드와 상관없이 살핀다.
actor GamePresence {
    private let link = DiscordLink(folder: folder)

    /// 디스코드의 소켓이 있는 폴더
    private static var folder: String {
        #if DEBUG
        // 숨긴 시험이 사용자의 진짜 디스코드 프로필을 바꾸지 않게 한다.
        if SelfTest.isInvisible { return ProcessInfo.processInfo.environment["WINRUNNER_DISCORD"] ?? "/nonexistent" }
        #endif
        return NSTemporaryDirectory()
    }

    /// 브라우저의 소식을 받는 포트
    private static var port: UInt16 {
        #if DEBUG
        if SelfTest.isInvisible { return MusicPresence.port + 1 }
        #endif
        return MusicPresence.port
    }

    @MainActor static func start(_ model: AppModel) {
        Task.detached(priority: .utility) { [weak model] in
            let presence = GamePresence()
            while let model {
                await model.windowsMode.markFromBehind()
                await presence.update(await model.gameSource())
                try? await Task.sleep(for: .seconds(5), tolerance: .seconds(1))
            }
        }
        Task.detached(priority: .utility) { [weak model] in
            let music = MusicPresence(folder: folder, port: port)
            while let model {
                await music.update(await model.musicSource())
                try? await Task.sleep(for: MusicPresence.interval)
            }
        }
    }

    private func update(_ source: (runner: WineRunner, app: String, hidden: Set<String>)?) {
        if let source { link.show(source.runner.runningGame(hidden: source.hidden), app: source.app) } else { link.close() }
    }
}
