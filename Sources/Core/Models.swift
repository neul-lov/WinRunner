import Foundation

/// 엔진 폴더의 manifest.json. 앱은 엔진의 위치와 지원 기능을 여기서만 읽는다.
public struct EngineManifest: Codable, Equatable, Sendable {
    public enum CPUMode: String, Codable, Sendable {
        case rosetta  // 인텔용 Wine을 Rosetta 2로 실행
        case arm64    // ARM64용 Wine
    }

    public var formatVersion: Int
    public var id: String
    public var name: String
    public var version: String
    public var cpuMode: CPUMode
    public var supports32Bit: Bool
    /// DXMT가 Metal로 바로 그리는 DirectX 버전. 비어 있으면 Wine에 들어 있는 방식만 쓴다.
    public var directXVersions: [Int]
    /// 엔진 폴더 기준 상대 경로
    public var winePath: String
    public var wineserverPath: String
    /// 이 엔진에서만 켤 Wine 설정(예: WINEMSYNC). 보틀 안의 프로그램이 모두 같은 값을 써야 하므로 엔진에 적는다.
    public var environment: [String: String]?

    public init(formatVersion: Int = 1, id: String, name: String, version: String, cpuMode: CPUMode,
                supports32Bit: Bool, directXVersions: [Int], winePath: String, wineserverPath: String,
                environment: [String: String]? = nil) {
        self.formatVersion = formatVersion
        self.id = id
        self.name = name
        self.version = version
        self.cpuMode = cpuMode
        self.supports32Bit = supports32Bit
        self.directXVersions = directXVersions
        self.winePath = winePath
        self.wineserverPath = wineserverPath
        self.environment = environment
    }
}

public struct Engine: Equatable, Sendable, Identifiable {
    public let manifest: EngineManifest
    public let directory: URL
    public var id: String { manifest.id }
    public var wine: URL { directory.appending(path: manifest.winePath) }
    public var wineserver: URL { directory.appending(path: manifest.wineserverPath) }
    /// 화면에 보여 줄 이름
    public var title: String {
        guard let low = manifest.directXVersions.min(), let high = manifest.directXVersions.max() else {
            return "기본 (Wine \(manifest.version))"
        }
        let fast = manifest.environment?["WINEMSYNC"] == "1" ? "빠른 게임용" : "게임용"
        return "\(fast) (DirectX \(low == high ? "\(low)" : "\(low)~\(high)"))"
    }
    /// 윈도우용 DLL이 있는 폴더(x86_64-windows, i386-windows)의 위치
    var library: URL { wine.deletingLastPathComponent().deletingLastPathComponent().appending(path: "lib/wine") }
    /// Wine Mono와 Gecko가 든 폴더
    var sharedData: URL { wine.deletingLastPathComponent().deletingLastPathComponent().appending(path: "share/wine") }
}

/// 보틀 폴더의 bottle.json
public struct BottleConfig: Codable, Equatable, Sendable {
    public var formatVersion: Int
    public var id: String
    public var name: String
    public var createdAt: Date
    public var engineID: String
    /// 보틀을 만든 엔진 버전
    public var engineVersion: String
    /// 맥의 개인 폴더와 외장 디스크를 윈도우 프로그램에 열어 줄지. 기본은 끔.
    public var macFolderAccess: Bool

    public init(formatVersion: Int = 1, id: String, name: String, createdAt: Date, engineID: String,
                engineVersion: String, macFolderAccess: Bool = false) {
        self.formatVersion = formatVersion
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.engineID = engineID
        self.engineVersion = engineVersion
        self.macFolderAccess = macFolderAccess
    }
}

public struct Bottle: Equatable, Sendable, Identifiable {
    public let config: BottleConfig
    public let directory: URL
    public var id: String { config.id }
    public var name: String { config.name }
    /// Wine이 WINEPREFIX로 쓰는 폴더
    public var prefix: URL { directory.appending(path: "prefix") }
}

public enum RunnerError: LocalizedError, Equatable {
    case noEngine
    case engineNotFound(String)
    case badManifest(String)
    case bottleNotFound(String)
    case emptyName
    case bottleRunning
    case outsideBottles
    case unsupportedFormat(Int)
    case commandFailed(String, Int32)
    case notIsolated([String])
    case outsideDrive
    case badFileName

    public var errorDescription: String? {
        switch self {
        case .noEngine: "사용할 수 있는 Wine 엔진이 없습니다."
        case .engineNotFound(let id): "이 보틀이 쓰는 엔진(\(id))을 찾을 수 없습니다."
        case .badManifest(let why): "엔진 정보가 올바르지 않습니다: \(why)"
        case .bottleNotFound(let id): "보틀(\(id))을 찾을 수 없습니다."
        case .emptyName: "보틀 이름을 입력해 주세요."
        case .bottleRunning: "실행 중인 프로그램을 먼저 종료해 주세요."
        case .outsideBottles: "보틀 폴더 밖의 항목은 삭제할 수 없습니다."
        case .unsupportedFormat(let v): "이 앱이 모르는 설정 형식입니다(버전 \(v))."
        case .commandFailed(let what, let code): "\(what) 작업이 실패했습니다(코드 \(code)). 로그를 확인해 주세요."
        case .outsideDrive: "보틀의 C: 드라이브 밖에서는 할 수 없는 작업입니다."
        case .badFileName: "쓸 수 없는 이름입니다. \\ / : * ? \" < > | 는 넣을 수 없습니다."
        case .notIsolated(let links): "맥 폴더 연결을 끄지 못했습니다: \(links.joined(separator: ", "))"
        }
    }
}

enum JSONFile {
    private struct Format: Decodable { var formatVersion: Int }

    static func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try Data(contentsOf: url)
        let format = try decoder.decode(Format.self, from: data).formatVersion
        guard format == 1 else { throw RunnerError.unsupportedFormat(format) }
        return try decoder.decode(type, from: data)
    }

    static func write<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
