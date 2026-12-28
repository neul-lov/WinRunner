import Foundation

/// 스팀 로그인 창과 상점이 까맣게 나오는 것을 고친다. 이유와 방법은 Helper/steamwebhelper.c에 있다.
///
/// 스팀은 켜질 때 자기 실행 파일을 검사해 다르면 다시 설치하므로, 앱에서 켤 때는 스팀의 -noverifyfiles 옵션으로 그 검사를 건너뛴다.
/// 업데이트는 그대로 된다. 업데이트나 재설치로 파일이 되돌아가면 보틀이 켜져 있는 동안 지켜보다가 다시 바꾼다.
/// 스팀이 다시 켜질 때는 파일 크기만 보므로 원래 파일과 크기, 날짜를 맞춰 재설치가 되풀이되지 않게 한다.
enum SteamScreen {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var watched = Set<String>()

    static func keepFixed(_ runner: WineRunner) {
        let prefix = runner.bottle.prefix
        _ = try? fix(prefix)
        guard lock.withLock({ watched.insert(prefix.path).inserted }) else { return }
        Thread.detachNewThread {
            var idle = 0, turn = 0
            // 보틀이 막 켜지는 중일 수 있으니 세 번 이어서 꺼져 있을 때만 그만둔다.
            while idle < 3 {
                Thread.sleep(forTimeInterval: 0.2)
                _ = try? fix(prefix)
                turn += 1
                if turn % 50 == 0 { idle = runner.isActive() ? 0 : idle + 1 }
            }
            lock.withLock { _ = watched.remove(prefix.path) }
        }
    }

    /// 스팀을 켜는 명령이면 검사를 건너뛰는 옵션을 붙인다.
    static func arguments(for program: String, _ arguments: [String]) -> [String] {
        let target = (program.lowercased() == "start.exe" ? arguments.last ?? "" : program).lowercased()
        guard ["steam.exe", "steam.lnk"].contains(where: { target.hasSuffix("\\" + $0) }) else { return arguments }
        return arguments + ["-noverifyfiles"]
    }

    /// 바꿨으면 true
    @discardableResult
    static func fix(_ prefix: URL) throws -> Bool {
        let cef = prefix.appending(path: "drive_c/Program Files (x86)/Steam/bin/cef/cef.win64")
        let file = cef.appending(path: "steamwebhelper.exe")
        guard var ours = Data(base64Encoded: HelperBinary.steamWebHelper), let before = info(file), before.size > ours.count,
              let handle = try? FileHandle(forReadingFrom: file) else { return false }
        let head = try handle.read(upToCount: ours.count) ?? Data()
        try handle.close()
        guard head != ours, head.starts(with: Data("MZ".utf8)) else { return false }
        // 스팀이 아직 쓰고 있는 파일은 건드리지 않는다.
        Thread.sleep(forTimeInterval: 0.1)
        guard let after = info(file), after == before else { return false }
        ours.append(Data(count: before.size - ours.count))
        let original = cef.appending(path: "steamwebhelper_real.exe")
        let new = cef.appending(path: "steamwebhelper_new.exe")
        try ours.write(to: new)
        try FileManager.default.setAttributes([.posixPermissions: 0o755, .modificationDate: before.date], ofItemAtPath: new.path)
        guard rename(file.path, original.path) == 0 else { return false }
        guard rename(new.path, file.path) == 0 else {
            rename(original.path, file.path)
            return false
        }
        return true
    }

    private struct Info: Equatable { var size: Int; var date: Date }
    private static func info(_ file: URL) -> Info? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: file.path),
              let size = a[.size] as? Int, let date = a[.modificationDate] as? Date else { return nil }
        return Info(size: size, date: date)
    }
}
