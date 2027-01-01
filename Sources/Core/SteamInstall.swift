import Foundation

/// 스팀 공식 설치 파일을 받아 보틀에 설치한다.
public enum SteamInstall {
    static let source = URL(string: "https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe")!
    /// 설치 파일에 서명한 회사의 이름. 지금은 첫 번째 것이다.
    static let companies: Set<String> = ["Valve Corp.", "Valve Corporation", "Valve"]
    public static let program = "C:\\Program Files (x86)\\Steam\\steam.exe"

    public static func isInstalled(in bottle: Bottle) -> Bool {
        FileManager.default.fileExists(atPath: bottle.prefix.path + "/drive_c/Program Files (x86)/Steam/steam.exe")
    }

    /// 설치가 끝날 때까지 기다린다. 실행은 하지 않는다.
    public static func run(_ runner: WineRunner) async throws {
        let (file, response) = try await URLSession.shared.download(from: source)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https" else {
            throw RunnerError.commandFailed("스팀 설치 파일 받기", -1)
        }
        guard Authenticode.isSigned(try Data(contentsOf: file, options: .mappedIfSafe), by: companies) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "받은 스팀 설치 파일에 Valve의 서명이 없어 실행하지 않았습니다. 잠시 뒤 다시 해 보세요."])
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
