/// 탐색기에서 고른 파일. 누르기, Shift와 Command를 함께 누르기, 화살표 키가 윈도우 탐색기처럼 움직이게 한다.
public struct FileSelection: Equatable, Sendable {
    public private(set) var ids: Set<String>
    /// Shift로 고를 때 시작하는 곳
    private var anchor: String?
    /// 마지막으로 고른 곳. 화살표는 여기서 움직인다.
    public private(set) var cursor: String?

    public init(_ ids: Set<String> = []) {
        self.ids = ids
        anchor = ids.count == 1 ? ids.first : nil
        cursor = anchor
    }

    public mutating func click(_ id: String, in all: [String], toggling: Bool = false, extending: Bool = false) {
        if extending, let from = anchor.flatMap(all.firstIndex), let to = all.firstIndex(of: id) {
            ids = Set(all[min(from, to)...max(from, to)])
        } else if toggling {
            ids.formSymmetricDifference([id])
            anchor = id
        } else {
            ids = [id]
            anchor = id
        }
        cursor = id
    }

    /// steps만큼 옮긴다. 끝을 넘으면 움직이지 않고, 고른 것이 없으면 처음 것을 고른다.
    public mutating func move(_ steps: Int, in all: [String], extending: Bool = false) {
        guard !all.isEmpty else { return }
        guard let at = cursor.flatMap(all.firstIndex) else { return click(all[0], in: all) }
        click(all.indices.contains(at + steps) ? all[at + steps] : all[at], in: all, extending: extending)
    }

    public mutating func keep(_ shown: [String]) {
        ids.formIntersection(shown)
        if let anchor, !shown.contains(anchor) { self.anchor = nil }
        if let cursor, !shown.contains(cursor) { self.cursor = nil }
    }
}
