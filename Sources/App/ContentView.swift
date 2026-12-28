import Core
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(model.bottles, selection: $model.selection) { bottle in
                Label(bottle.name, systemImage: "shippingbox")
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .toolbar {
                Button("새 보틀", systemImage: "plus") {
                    newName = ""
                    naming = true
                }
                .disabled(model.busy != nil)
            }
        } detail: {
            if let bottle = model.selected {
                BottleView(bottle: bottle)
            } else {
                ContentUnavailableView {
                    Label("보틀이 없습니다", systemImage: "shippingbox")
                } description: {
                    Text("보틀은 윈도우 프로그램을 설치하고 실행하는 공간입니다.")
                } actions: {
                    Button("새 보틀 만들기") { naming = true }.disabled(model.busy != nil)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let busy = model.busy {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(busy)
                }
                .padding(8)
                .frame(maxWidth: .infinity)
                .background(.bar)
            }
        }
        .alert("새 보틀", isPresented: $naming) {
            TextField("이름", text: $newName)
            Button("만들기") { model.create(name: newName) }
            Button("취소", role: .cancel) {}
        }
        .alert("문제가 생겼습니다", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("확인") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .task(id: model.selection) {
            while !Task.isCancelled {
                // 윈도우 모드에서는 이 창이 보이지 않으므로 상태 확인을 쉰다.
                if !model.windowsMode.isOn {
                    if model.busy == nil { model.reload() }
                    await model.refresh()
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

struct BottleView: View {
    @Environment(AppModel.self) private var model
    let bottle: Bottle
    @State private var confirmingStop = false
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Label(model.active ? "실행 중" : "꺼짐", systemImage: "circle.fill")
                    .foregroundStyle(model.active ? .green : .secondary)
                Label(model.isolated ? "맥 폴더 연결 꺼짐" : "맥 폴더 연결 있음",
                      systemImage: model.isolated ? "lock.fill" : "lock.open.fill")
                    .foregroundStyle(model.isolated ? Color.secondary : .orange)
                Picker("엔진", selection: Binding(
                    get: { bottle.config.engineID }, set: { model.setEngine($0, for: bottle) })) {
                    ForEach(model.engines) { Text($0.title).tag($0.id) }
                }
                .frame(width: 270)
                .disabled(model.active || model.busy != nil)
                .help("DirectX 10, 11 게임은 게임용 엔진을 쓰세요. 실행 중에는 바꿀 수 없습니다.")
            }
            HStack {
                Button("윈도우 모드", systemImage: "macwindow.on.rectangle") { model.enterWindowsMode() }
                    .buttonStyle(.borderedProminent)
                Text(model.hotKeyWorks ? "맥 바탕화면의 빈 곳을 두 손가락으로 오른쪽으로 쓸거나 Control+Option+M을 누르면 윈도우로 갑니다."
                    : "Control+Option+M을 다른 앱이 쓰고 있어 단축키가 꺼져 있습니다.")
                    .foregroundStyle(.secondary)
            }
            .disabled(model.busy != nil)
            HStack {
                Button("메모장 실행", systemImage: "play.fill") { model.runNotepad(in: bottle) }
                Button("종료") { model.closeNotepad(in: bottle) }.disabled(!model.active)
                Button("강제 종료") { confirmingStop = true }.disabled(!model.active)
                Spacer()
                Button("보틀 삭제", role: .destructive) { confirmingDelete = true }.disabled(model.active)
            }
            .disabled(model.busy != nil)
            Text("마지막 로그").font(.headline)
            ScrollView {
                Text(model.log.isEmpty ? "아직 로그가 없습니다." : model.log)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 6))
        }
        .padding()
        .navigationTitle(bottle.name)
        .confirmationDialog("강제 종료할까요?", isPresented: $confirmingStop) {
            Button("강제 종료", role: .destructive) { model.forceStop(bottle) }
        } message: {
            Text("저장하지 않은 내용은 사라집니다.")
        }
        .confirmationDialog("'\(bottle.name)' 보틀을 삭제할까요?", isPresented: $confirmingDelete) {
            Button("휴지통으로 옮기기", role: .destructive) { model.delete(bottle) }
        } message: {
            Text("보틀 안에 저장한 파일도 함께 옮겨집니다.")
        }
    }
}
