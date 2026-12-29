import Foundation

/// 스팀 공식 설치 파일을 받아 보틀에 설치한다.
public enum SteamInstall {
    static let source = URL(string: "https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe")!
    public static let program = "C:\\Program Files (x86)\\Steam\\steam.exe"

    public static func isInstalled(in bottle: Bottle) -> Bool {
        FileManager.default.fileExists(atPath: bottle.prefix.path + "/drive_c/Program Files (x86)/Steam/steam.exe")
    }

    /// 설치가 끝날 때까지 기다린다. 실행은 하지 않는다.
    public static func run(_ runner: WineRunner) async throws {
        let (file, response) = try await URLSession.shared.download(from: source)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https",
              try Data(contentsOf: file, options: .mappedIfSafe).starts(with: Data("MZ".utf8)) else {
            throw RunnerError.commandFailed("스팀 설치 파일 받기", -1)
        }
        let files = BottleFiles(bottle: runner.bottle)
        let setup = try files.newDownload(named: "SteamSetup.exe")
        try FileManager.default.moveItem(at: file, to: setup)
        let code = try await withCheckedThrowingContinuation { (done: CheckedContinuation<Int32, Error>) in
            do { try runner.start(files.windowsPath(setup), arguments: ["/S"]) { code, _ in done.resume(returning: code) } } catch { done.resume(throwing: error) }
        }
        guard code == 0, isInstalled(in: runner.bottle) else { throw RunnerError.commandFailed("스팀 설치", code) }
        try? FileManager.default.removeItem(at: setup)
    }
}
