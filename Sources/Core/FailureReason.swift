import Foundation

/// 켜자마자 꺼진 프로그램의 로그에서 사용자가 알아들을 수 있는 이유를 찾는다. 모르면 nil.
public enum FailureReason {
    public static func find(in log: URL) -> String? {
        guard let file = try? FileHandle(forReadingFrom: log) else { return nil }
        defer { try? file.close() }
        // 이유는 시작할 때나 끝날 때 적힌다. 로그가 아주 커도 앞과 뒤의 1MB만 읽는다.
        let part = 1 << 20
        guard var data = try? file.read(upToCount: part), let size = try? file.seekToEnd() else { return nil }
        if size > UInt64(part), (try? file.seek(toOffset: max(UInt64(part), size - UInt64(part)))) != nil, let end = try? file.readToEnd() { data += end }
        return find(in: String(decoding: data, as: UTF8.self))
    }

    static func find(in log: String) -> String? {
        if let missing = log.firstMatch(of: /Library ([^\s"]+) \(which is needed by/) {
            return "필요한 파일 \(missing.1)이(가) 없습니다. 프로그램 폴더를 통째로 옮겼는지, 압축을 모두 풀었는지 확인해 보세요."
        }
        if log.contains("Download the .NET runtime") || log.contains("missing_runtime=true") {
            return "마이크로소프트의 .NET 데스크톱 런타임이 필요합니다. dotnet.microsoft.com에서 받아 윈도우 모드에서 설치하면 됩니다."
        }
        if log.contains("Wine Mono is not installed") { return "이 엔진에 .NET Framework를 대신하는 부품(Wine Mono)이 없습니다." }
        if log.contains("Bad EXE format") || log.contains("ShellExecuteEx failed: Bad") { return "이 맥에서 돌릴 수 없는 종류의 실행 파일입니다." }
        if log.contains("Unhandled page fault") || log.contains("Unhandled exception") || log.contains("Unhandled illegal instruction") {
            return "프로그램이 도중에 멈췄습니다."
        }
        return nil
    }
}
