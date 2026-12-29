import Core
import SwiftUI

/// 맥에서 윈도우를 관리하는 창. 평소에는 열 필요가 없다.
struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let bottle = model.selected {
                ManagerView(bottle: bottle)
            } else {
                ContentUnavailableView {
                    Label("윈도우가 아직 없습니다", systemImage: "macwindow")
                } actions: {
                    Button("윈도우 만들기") { model.createWindows() }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.busy != nil)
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
        .alert("문제가 생겼습니다", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("확인") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .task(id: model.selection) {
            while !Task.isCancelled {
                // 창을 닫았거나 윈도우 모드에 있으면 상태 확인을 쉰다. 확인할 때마다 Wine 프로그램을 하나씩 켜기 때문이다.
                if model.isManagerVisible() {
                    if model.busy == nil { model.reload() }
                    await model.refresh()
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

private struct ManagerView: View {
    @Environment(AppModel.self) private var model
    let bottle: Bottle
    @State private var confirmingStop = false
    @State private var confirmingDelete = false
    @State private var advanced = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Label(model.active ? "윈도우 프로그램 실행 중" : "꺼짐", systemImage: "circle.fill")
                    .foregroundStyle(model.active ? .green : .secondary)
                Label(model.isolated ? "맥 폴더 연결 꺼짐" : "맥 폴더 연결 있음",
                      systemImage: model.isolated ? "lock.fill" : "lock.open.fill")
                    .foregroundStyle(model.isolated ? Color.secondary : .orange)
            }
            HStack {
                Button("윈도우로 가기", systemImage: "macwindow") { model.enterWindowsMode() }
                    .buttonStyle(.borderedProminent)
                Button("윈도우 프로그램 모두 끄기") { confirmingStop = true }.disabled(!model.active)
            }
            .disabled(model.busy != nil)
            Text("맥 메뉴 막대의 '윈도우'나 Dock의 WinRunner를 눌러도 하던 화면으로 갑니다."
                + (model.hotKeyWorks ? " Control+Option+M도 됩니다." : " Control+Option+M은 다른 앱이 쓰고 있습니다."))
                .foregroundStyle(.secondary)
            DisclosureGroup("고급", isExpanded: $advanced) { settings.padding(.top, 8) }
            Spacer(minLength: 0)
        }
        .padding()
        .confirmationDialog("윈도우 프로그램을 모두 끌까요?", isPresented: $confirmingStop) {
            Button("모두 끄기", role: .destructive) { model.forceStop(bottle) }
        } message: {
            Text("저장하지 않은 내용은 사라집니다.")
        }
        .confirmationDialog("'\(bottle.name)' 공간을 삭제할까요?", isPresented: $confirmingDelete) {
            Button("휴지통으로 옮기기", role: .destructive) { model.delete(bottle) }
        } message: {
            Text("여기에 설치한 프로그램과 저장한 파일도 함께 옮겨집니다.")
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("그래픽 엔진", selection: Binding(
                get: { bottle.config.engineID }, set: { model.setEngine($0, for: bottle) })) {
                ForEach(model.engines) { Text($0.title).tag($0.id) }
            }
            .frame(width: 340)
            .disabled(model.active || model.busy != nil)
            .help("DirectX 10, 11 게임은 게임용 엔진이 필요합니다. 실행 중에는 바꿀 수 없습니다.")
            if model.bottles.count > 1 {
                HStack {
                    Picker("여는 공간", selection: Binding(get: { bottle.id }, set: { model.choose($0) })) {
                        ForEach(model.bottles) { Text($0.name).tag($0.id) }
                    }
                    .frame(width: 340)
                    Button("이 공간 삭제", role: .destructive) { confirmingDelete = true }.disabled(model.active)
                }
                .disabled(model.busy != nil)
                Text("공간마다 설치한 프로그램이 따로 있습니다. 고른 공간이 늘 열립니다.").font(.callout).foregroundStyle(.secondary)
            }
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
    }
}
