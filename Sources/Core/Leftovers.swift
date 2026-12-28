import Darwin
import Foundation

/// 오류로 멈춘 윈도우 프로그램은 `wineserver -k`에도 끝나지 않고 닫히지 않는 창을 남긴다. 그런 프로세스를 찾는다.
enum Leftovers {
    /// 이 엔진으로 실행 중이고, 지금 폴더가 이 보틀 안인 프로세스
    static func find(engine: URL, bottle: URL) -> [pid_t] {
        let engine = engine.resolvingSymlinksInPath().path + "/", bottle = bottle.resolvingSymlinksInPath().path + "/"
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(Int(max(0, count))).filter { pid in
            var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4), info = proc_vnodepathinfo()
            guard pid > 0, proc_pidpath(pid, &path, UInt32(path.count)) > 0, text(path).hasPrefix(engine),
                  proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, Int32(MemoryLayout.size(ofValue: info))) > 0 else { return false }
            let folder = withUnsafeBytes(of: info.pvi_cdir.vip_path) { text(Array($0.bindMemory(to: CChar.self))) }
            return (folder + "/").hasPrefix(bottle)
        }
    }

    static func startDate(of pid: pid_t) -> Date? {
        var info = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout.size(ofValue: info))) > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(info.pbi_start_tvsec))
    }

    private static func text(_ chars: [CChar]) -> String {
        String(decoding: chars.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}
