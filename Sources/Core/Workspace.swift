import Foundation

/// engines, bottles, logs가 들어 있는 작업 폴더
public struct Workspace: Sendable {
    public let root: URL
    public var engines: URL { root.appending(path: "engines") }
    public var bottles: URL { root.appending(path: "bottles") }
    public var logs: URL { root.appending(path: "logs") }

    public init(root: URL) {
        self.root = root.resolvingSymlinksInPath()
    }

    /// WINRUNNER_HOME, 앱에 기록된 경로, ~/develop/win-runner 순서로 찾는다.
    public static func standard() -> Workspace {
        let path = ProcessInfo.processInfo.environment["WINRUNNER_HOME"]
            ?? Bundle.main.object(forInfoDictionaryKey: "WinRunnerHome") as? String
            ?? NSHomeDirectory() + "/develop/win-runner"
        return Workspace(root: URL(filePath: path, directoryHint: .isDirectory))
    }

    // MARK: 엔진

    /// 새 보틀은 첫 엔진을 쓰므로 그릴 수 있는 DirectX 버전이 많은 엔진이 먼저 온다.
    public func listEngines() -> [Engine] {
        subfolders(of: engines).compactMap { try? loadEngine(at: $0) }.sorted {
            let (a, b) = ($0.manifest.directXVersions.count, $1.manifest.directXVersions.count)
            // 새 보틀은 맨 앞의 엔진을 쓴다. 같은 종류면 빠른 엔진(이름이 더 긴 쪽)이 먼저다.
            return a == b ? $0.id > $1.id : a > b
        }
    }

    public func engine(id: String) throws -> Engine {
        guard let engine = listEngines().first(where: { $0.id == id }) else {
            throw RunnerError.engineNotFound(id)
        }
        return engine
    }

    func loadEngine(at directory: URL) throws -> Engine {
        let manifest = try JSONFile.read(EngineManifest.self, from: directory.appending(path: "manifest.json"))
        for path in [manifest.winePath, manifest.wineserverPath] {
            guard !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else {
                throw RunnerError.badManifest("엔진 폴더 밖의 경로 \(path)")
            }
            guard FileManager.default.isExecutableFile(atPath: directory.appending(path: path).path) else {
                throw RunnerError.badManifest("실행 파일 없음 \(path)")
            }
        }
        return Engine(manifest: manifest, directory: directory)
    }

    // MARK: 보틀

    /// bottle.json이 있는 폴더만 이 앱의 보틀로 본다.
    public func listBottles() -> [Bottle] {
        subfolders(of: bottles)
            .compactMap { dir in
                (try? JSONFile.read(BottleConfig.self, from: dir.appending(path: "bottle.json")))
                    .flatMap { $0.id == dir.lastPathComponent ? Bottle(config: $0, directory: dir) : nil }
            }
            .sorted { $0.config.createdAt < $1.config.createdAt }
    }

    public func bottle(id: String) throws -> Bottle {
        guard let bottle = listBottles().first(where: { $0.id == id }) else {
            throw RunnerError.bottleNotFound(id)
        }
        return bottle
    }

    public func createBottle(name: String, engine: Engine) throws -> Bottle {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw RunnerError.emptyName }
        let id = "bottle-" + UUID().uuidString.prefix(8).lowercased()
        let directory = bottles.appending(path: id)
        let config = BottleConfig(id: id, name: name, createdAt: Date(), engineID: engine.id,
                                  engineVersion: engine.manifest.version)
        let bottle = Bottle(config: config, directory: directory)
        try FileManager.default.createDirectory(at: bottle.prefix, withIntermediateDirectories: true)
        do {
            let runner = WineRunner(workspace: self, bottle: bottle, engine: engine)
            try runner.initializePrefix()
            // 끝까지 성공한 보틀만 목록에 나오도록 설정은 마지막에 쓴다.
            try JSONFile.write(config, to: directory.appending(path: "bottle.json"))
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
        return bottle
    }

    /// 보틀이 쓰는 엔진을 바꾼다. 설치한 프로그램과 파일은 그대로 남는다.
    public func setEngine(_ engine: Engine, for bottle: Bottle) throws {
        var config = try self.bottle(id: bottle.id).config
        guard config.engineID != engine.id else { return }
        if let old = try? self.engine(id: config.engineID),
           WineRunner(workspace: self, bottle: bottle, engine: old).isActive() {
            throw RunnerError.bottleRunning
        }
        config.engineID = engine.id
        config.engineVersion = engine.manifest.version
        try JSONFile.write(config, to: bottle.directory.appending(path: "bottle.json"))
    }

    /// 보틀을 휴지통으로 옮긴다.
    public func deleteBottle(_ bottle: Bottle) throws {
        let directory = bottle.directory.standardizedFileURL
        guard directory.deletingLastPathComponent().path == bottles.standardizedFileURL.path,
              FileManager.default.fileExists(atPath: directory.appending(path: "bottle.json").path) else {
            throw RunnerError.outsideBottles
        }
        if let engine = try? engine(id: bottle.config.engineID),
           WineRunner(workspace: self, bottle: bottle, engine: engine).isActive() {
            throw RunnerError.bottleRunning
        }
        try FileManager.default.trashItem(at: directory, resultingItemURL: nil)
    }

    // MARK: 로그

    /// 최신 로그가 먼저 온다.
    public func logFiles(for bottle: Bottle) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: logs.appending(path: bottle.id), includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "log" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// 한국어 윈도우 프로그램은 CP949로 쓰기도 해서 줄마다 맞는 글자 방식을 고른다.
    /// last를 주면 뒤에서 그 바이트만큼만, 줄이 잘리지 않게 읽는다.
    public func readLog(_ url: URL, last: Int = .max) -> String {
        let cp949 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
        guard let file = try? FileHandle(forReadingFrom: url), let size = try? file.seekToEnd() else { return "" }
        defer { try? file.close() }
        let skipped = size > UInt64(last) ? size - UInt64(last) : 0
        guard (try? file.seek(toOffset: skipped)) != nil, var data = try? file.readToEnd() ?? Data() else { return "" }
        if skipped > 0, let end = data.firstIndex(of: UInt8(ascii: "\n")) { data = data[(end + 1)...] }
        return data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map { line in
            String(data: line, encoding: .utf8) ?? String(data: line, encoding: cp949)
                ?? String(decoding: line, as: UTF8.self)
        }.joined(separator: "\n").replacingOccurrences(of: "\r", with: "")
    }

    func newLogFile(for bottle: Bottle, program: String) throws -> URL {
        let folder = logs.appending(path: bottle.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let base = program.split(whereSeparator: { "/\\:".contains($0) }).last.map(String.init) ?? "program"
        // 같은 순간에 시작한 프로그램끼리 로그가 섞이지 않게, 아직 없는 이름으로 파일을 먼저 만든다.
        while true {
            let file = folder.appending(path: "\(formatter.string(from: Date()))-\(base).log")
            do {
                try Data().write(to: file, options: .withoutOverwriting)
                return file
            } catch CocoaError.fileWriteFileExists {
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
    }

    private func subfolders(of url: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }
}
