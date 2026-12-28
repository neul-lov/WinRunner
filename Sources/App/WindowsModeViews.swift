import Core
import SwiftUI

/// 직접 그린 배경. 밤하늘 아래 겹친 언덕.
struct Wallpaper: View {
    var body: some View {
        Canvas { context, size in
            let sky = Gradient(colors: [Color(red: 0.05, green: 0.09, blue: 0.22), Color(red: 0.16, green: 0.30, blue: 0.48),
                                        Color(red: 0.93, green: 0.58, blue: 0.45)])
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.85)))
            let sun = CGRect(x: size.width * 0.68, y: size.height * 0.46, width: size.height * 0.16, height: size.height * 0.16)
            context.fill(Path(ellipseIn: sun), with: .color(Color(red: 1, green: 0.86, blue: 0.68)))
            let hills: [(Double, Double, Double, Color)] = [
                (0.62, 0.050, 0.4, Color(red: 0.36, green: 0.33, blue: 0.50)),
                (0.71, 0.060, 2.1, Color(red: 0.20, green: 0.24, blue: 0.42)),
                (0.81, 0.045, 4.0, Color(red: 0.10, green: 0.15, blue: 0.30)),
            ]
            for (base, height, phase, color) in hills {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for step in 0...80 {
                    let t = Double(step) / 80
                    let wave = sin(t * 5 + phase) + 0.4 * sin(t * 11 + phase * 2)
                    path.addLine(to: CGPoint(x: size.width * t, y: size.height * (base - height * wave)))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                context.fill(path, with: .color(color))
            }
        }
    }
}

private let korean = Locale(identifier: "ko_KR")

struct LockView: View {
    @Environment(WindowsMode.self) private var mode

    var body: some View {
        ZStack {
            Wallpaper()
            VStack(spacing: 4) {
                Text(mode.now, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    .font(.system(size: 110, weight: .semibold))
                    .environment(\.locale, Locale(identifier: "ko_KR@hours=h23"))
                Text(mode.now, format: .dateTime.month(.wide).day().weekday(.wide).locale(korean))
                    .font(.system(size: 26, weight: .medium))
                Spacer()
                Text("클릭하거나 아무 키나 누르면 바탕화면으로 갑니다")
                    .font(.title3)
                Text("Esc 또는 Control+Option+M: 맥으로")
                    .font(.callout)
                    .opacity(0.8)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 6)
            .padding(.vertical, 110)
        }
    }
}

struct DesktopView: View {
    @Environment(WindowsMode.self) private var mode
    @State private var selection: BottleProgram.ID?

    private var icons: [BottleProgram] {
        BottleProgram.builtIn.filter { [.files, .notepad, .minesweeper].contains($0.kind) } + mode.catalog.desktop
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Wallpaper()
                .onTapGesture { selection = nil }
            LazyHGrid(rows: [GridItem(.adaptive(minimum: 96), spacing: 6)], spacing: 6) {
                ForEach(icons) { program in
                    VStack(spacing: 6) {
                        ProgramIcon(kind: program.kind, size: 46)
                        Text(program.name)
                            .font(.system(size: 12))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .shadow(color: .black, radius: 2)
                    }
                    .frame(width: 88, height: 92)
                    .background(.white.opacity(selection == program.id ? 0.22 : 0.001), in: .rect(cornerRadius: 6))
                    .onTapGesture(count: 2) { mode.run(program) }
                    .simultaneousGesture(TapGesture().onEnded { selection = program.id })
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.top, 48)
            .padding(.leading, 14)
            .padding(.bottom, WindowsMode.taskbarHeight + 12)
            .fixedSize(horizontal: true, vertical: false)
            if let toast = mode.toast {
                Text(toast)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.7), in: .rect(cornerRadius: 8))
                    .foregroundStyle(.white)
                    .padding(.trailing, 16)
                    .padding(.bottom, WindowsMode.taskbarHeight + 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct TaskbarView: View {
    @Environment(WindowsMode.self) private var mode

    var body: some View {
        ZStack {
            HStack(spacing: 4) {
                TaskbarButton(isOpen: false, isFocused: mode.isStartOpen, help: "시작") {
                    mode.setStart(open: !mode.isStartOpen)
                } label: {
                    Image(systemName: "circle.hexagongrid.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.linearGradient(colors: [.cyan, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                ForEach(mode.windows) { window in
                    TaskbarButton(isOpen: true, isFocused: window.isFocused && !window.isMinimized, help: window.title) {
                        mode.toggle(window)
                    } label: {
                        HStack(spacing: 6) {
                            ProgramIcon(kind: .init(executable: window.executable), size: 24)
                            Text(window.title).font(.system(size: 12)).lineLimit(1).frame(maxWidth: 130, alignment: .leading)
                        }
                    }
                    .contextMenu { Button("창 닫기") { mode.close(window) } }
                }
            }
            .padding(.horizontal, 190)
            HStack {
                Spacer()
                TaskbarButton(isOpen: false, isFocused: false, help: "맥으로 돌아가기(Control+Option+M)") {
                    mode.leave()
                } label: {
                    Label("맥으로", systemImage: "arrow.uturn.backward").font(.system(size: 12, weight: .medium))
                }
                VStack(alignment: .trailing, spacing: 1) {
                    Text(mode.now, format: .dateTime.hour().minute().locale(korean))
                    Text(mode.now, format: .iso8601.year().month().day())
                }
                .font(.system(size: 12))
                .monospacedDigit()
            }
            .padding(.trailing, 14)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.09, green: 0.12, blue: 0.21).opacity(0.97))
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.12)).frame(height: 1) }
    }
}

private struct TaskbarButton<Label: View>: View {
    let isOpen: Bool
    let isFocused: Bool
    let help: String
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label
                .padding(.horizontal, 9)
                .frame(height: 40)
                .background(.white.opacity(isFocused ? 0.16 : hovering ? 0.10 : 0.001), in: .rect(cornerRadius: 6))
                .overlay(alignment: .bottom) {
                    if isOpen {
                        Capsule().fill(isFocused ? Color.cyan : .white.opacity(0.5))
                            .frame(width: isFocused ? 18 : 7, height: 3)
                    }
                }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct StartMenuView: View {
    @Environment(WindowsMode.self) private var mode
    @State private var query = ""
    @FocusState private var searching: Bool

    private var programs: [BottleProgram] {
        let all = mode.catalog.installed + BottleProgram.builtIn
        return query.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("프로그램 검색", text: $query)
                .textFieldStyle(.plain)
                .focused($searching)
                .onSubmit { programs.first.map(mode.run) }
                .padding(10)
                .background(.white.opacity(0.10), in: .rect(cornerRadius: 8))
            Text(query.isEmpty ? "모든 프로그램" : "검색 결과").font(.headline)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 14) {
                    ForEach(programs) { program in
                        Button { mode.run(program) } label: {
                            VStack(spacing: 6) {
                                ProgramIcon(kind: program.kind, size: 40)
                                Text(program.name).font(.system(size: 12)).lineLimit(2).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity, minHeight: 84)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if programs.isEmpty { Text("찾은 프로그램이 없습니다.").foregroundStyle(.secondary).padding(.top, 30) }
            }
            Divider()
            HStack {
                Button("잠금화면", systemImage: "lock") { mode.showLock() }
                Spacer()
                Button("맥으로 돌아가기", systemImage: "arrow.uturn.backward") { mode.leave() }
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .foregroundStyle(.white)
        .background(Color(red: 0.11, green: 0.14, blue: 0.24).opacity(0.98), in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.14)) }
        .onChange(of: mode.isStartOpen, initial: true) { _, open in
            query = ""
            searching = open
        }
    }
}

struct ProgramIcon: View {
    let kind: BottleProgram.Kind
    let size: CGFloat

    var body: some View {
        let (symbol, color): (String, Color) = switch kind {
        case .notepad: ("note.text", .blue)
        case .wordpad: ("doc.richtext", .indigo)
        case .files: ("folder.fill", .orange)
        case .minesweeper: ("flag.fill", .red)
        case .tasks: ("waveform.path.ecg", .green)
        case .control: ("slider.horizontal.3", .gray)
        case .installed: ("app.dashed", .teal)
        }
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: .rect(cornerRadius: size * 0.2))
    }
}

private extension BottleProgram.Kind {
    init(executable: String) {
        let name = executable.split(separator: "\\").last?.lowercased() ?? ""
        self = BottleProgram.builtIn.first { $0.command.lowercased().hasSuffix(name) && !name.isEmpty }?.kind ?? .installed
    }
}
