import Core
import Foundation

let usage = """
사용법: winrunner <명령>
  engines                         엔진 목록
  list                            보틀 목록
  create <이름>                   보틀 만들기
  run <보틀 ID> <프로그램> [인자]  실행하고 끝날 때까지 기다리기
  close <보틀 ID> <프로그램>      창 닫기 요청
  steam <보틀 ID>                 스팀 설치
  engine <보틀 ID> <엔진 ID>      보틀이 쓰는 엔진 바꾸기
  stop <보틀 ID>                  강제 종료
  check <보틀 ID>                 맥 폴더 연결이 꺼졌는지 확인
  log <보틀 ID>                   마지막 로그 보기
  delete <보틀 ID>                휴지통으로 옮기기
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let workspace = Workspace.standard()
let args = Array(CommandLine.arguments.dropFirst())

func argument(_ index: Int) -> String {
    guard args.indices.contains(index) else { fail(usage) }
    return args[index]
}

do {
    switch args.first {
    case "engines":
        for e in workspace.listEngines() { print(e.id, e.manifest.name, e.manifest.version, separator: "\t") }
    case "list":
        for b in workspace.listBottles() { print(b.id, b.name, b.config.engineID, separator: "\t") }
    case "create":
        guard let engine = workspace.listEngines().first else { throw RunnerError.noEngine }
        print(try workspace.createBottle(name: argument(1), engine: engine).id)
    case "run":
        let runner = try WineRunner(workspace: workspace, bottle: workspace.bottle(id: argument(1)))
        try runner.applyWindowsLook()
        let log = try runner.start(argument(2), arguments: Array(args.dropFirst(3))) { code, _ in exit(code) }
        print("로그:", log.path)
        dispatchMain()
    case "close":
        try WineRunner(workspace: workspace, bottle: workspace.bottle(id: argument(1))).requestClose(argument(2))
    case "steam":
        try await SteamInstall.run(WineRunner(workspace: workspace, bottle: workspace.bottle(id: argument(1))))
        print("스팀을 설치했습니다.")
    case "engine":
        try workspace.setEngine(workspace.engine(id: argument(2)), for: workspace.bottle(id: argument(1)))
    case "stop":
        try WineRunner(workspace: workspace, bottle: workspace.bottle(id: argument(1))).forceStop()
    case "check":
        let links = Isolation.outsideLinks(in: try workspace.bottle(id: argument(1)).prefix)
        if !links.isEmpty { fail("맥 폴더 연결 있음: " + links.joined(separator: ", ")) }
        print("맥 폴더 연결 꺼짐")
    case "log":
        guard let log = workspace.logFiles(for: try workspace.bottle(id: argument(1))).first else { fail("로그 없음") }
        print(workspace.readLog(log))
    case "delete":
        try workspace.deleteBottle(workspace.bottle(id: argument(1)))
    default:
        fail(usage)
    }
} catch {
    fail(error.localizedDescription)
}
