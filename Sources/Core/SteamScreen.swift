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
                // 스팀은 업데이트를 받자마자 화면 프로그램을 켠다. 그 사이에 켜진 원래 것을 끝내면 스팀이 바꾼 것으로 다시 켠다.
                if (try? fix(prefix)) == true { try? runner.requestClose("steamwebhelper.exe", force: true) }
                turn += 1
                if turn % 50 == 0 { idle = runner.isActive() ? 0 : idle + 1 }
            }
            lock.withLock { _ = watched.remove(prefix.path) }
        }
    }

    /// 막 설치한 스팀은 처음 켤 때 나머지 파일을 받는다. 그 전에 검사를 건너뛰면 아무것도 받지 않고 멈춘다.
    static func isReady(_ prefix: URL) -> Bool {
        FileManager.default.fileExists(atPath: prefix.path + "/drive_c/Program Files (x86)/Steam/bin/cef/cef.win64/steamwebhelper_real.exe")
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
        let original = cef.appending(path: "steamwebhelper_real.exe")
        // 진짜 파일은 서명으로 끝난다. 끝이 0으로만 차 있으면 이 앱의 옛 버전이 넣은 것이므로 원래 파일을 덮지 않는다.
        let end = try tail(of: file, before.size)
        let isOldOurs = info(original) != nil && end.allSatisfy { $0 == 0 }
        // 스팀이 아직 쓰고 있는 파일은 건드리지 않는다.
        Thread.sleep(forTimeInterval: 0.1)
        guard let after = info(file), after == before else { return false }
        ours.append(Data(count: before.size - ours.count))
        let new = cef.appending(path: "steamwebhelper_new.exe")
        try ours.write(to: new)
        try FileManager.default.setAttributes([.posixPermissions: 0o755, .modificationDate: before.date], ofItemAtPath: new.path)
        guard isOldOurs || rename(file.path, original.path) == 0 else { return false }
        guard rename(new.path, file.path) == 0 else {
            if !isOldOurs { rename(original.path, file.path) }
            return false
        }
        return true
    }

    private static func tail(of file: URL, _ size: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(size - 4096))
        return try handle.readToEnd() ?? Data()
    }

    private struct Info: Equatable { var size: Int; var date: Date }
    private static func info(_ file: URL) -> Info? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: file.path),
              let size = a[.size] as? Int, let date = a[.modificationDate] as? Date else { return nil }
        return Info(size: size, date: date)
    }
}
