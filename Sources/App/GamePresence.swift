import Core
import Foundation

/// 윈도우에서 켜진 스팀 게임을 살펴 이 맥의 디스코드에 알린다. 게임에는 손대지 않고 켜져 있는 프로그램의 이름만 본다.
/// 맥 화면에 있을 때도 게임은 계속 돌므로 윈도우 모드와 상관없이 살핀다.
actor GamePresence {
    private let link = DiscordLink()

    @MainActor static func start(_ model: AppModel) {
        Task.detached(priority: .utility) { [weak model] in
            let presence = GamePresence()
            while let model {
                await presence.update(await model.gameSource())
                try? await Task.sleep(for: .seconds(5), tolerance: .seconds(1))
            }
        }
        Task.detached(priority: .utility) { [weak model] in
            let music = MusicPresence()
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
