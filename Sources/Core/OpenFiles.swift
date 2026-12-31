import Darwin
import Foundation

/// 프로세스가 열어 둔 파일과 기다리는 포트. 맥이 알려 주는 값만 읽으며 권한은 필요 없다.
enum OpenFiles {
    private static func list(_ pid: pid_t) -> [proc_fdinfo] {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0), one = MemoryLayout<proc_fdinfo>.stride
        guard size > 0 else { return [] }
        var all = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / one + 32)
        let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &all, Int32(all.count * one))
        return Array(all.prefix(max(0, Int(used)) / one))
    }

    /// 이 프로세스들이 연결을 기다리는 TCP 포트
    static func listeningPorts(_ pids: [pid_t]) -> Set<Int> {
        var ports = Set<Int>()
        for pid in pids {
            for file in list(pid) where file.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
                var info = socket_fdinfo()
                let size = Int32(MemoryLayout<socket_fdinfo>.size)
                guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
                      info.psi.soi_kind == Int32(SOCKINFO_TCP), info.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
                ports.insert(Int(UInt16(truncatingIfNeeded: info.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport).byteSwapped))
            }
        }
        return ports
    }

    /// 이 프로세스들이 열어 둔 파일의 경로
    static func paths(_ pids: [pid_t]) -> Set<String> {
        var paths = Set<String>()
        for pid in pids {
            for file in list(pid) where file.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
                var info = vnode_fdinfowithpath()
                let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
                guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { continue }
                paths.insert(withUnsafeBytes(of: info.pvip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) })
            }
        }
        return paths
    }
}
