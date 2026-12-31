import CoreGraphics

/// 창 전환 화면에 놓을 미리보기 카드의 크기와 줄 나누기. 윈도우 11처럼 높이는 모두 같고 너비는 창 모양을 따른다.
public struct SwitcherLayout: Equatable, Sendable {
    public static let title: CGFloat = 36, spacing: CGFloat = 16, padding: CGFloat = 24

    /// 줄마다 그 줄에 놓을 창의 순서
    public let rows: [Range<Int>]
    /// 제목 줄을 뺀 미리보기 크기
    public let sizes: [CGSize]
    /// 전환 화면 전체 크기
    public let size: CGSize

    /// aspects는 창마다 너비 / 높이. 다 들어갈 때까지 미리보기를 줄인다.
    public init(aspects: [CGFloat], in area: CGSize, height: CGFloat = 170, padding: CGFloat = Self.padding) {
        var height = height
        while true {
            let sizes = aspects.map { CGSize(width: (height * min(max($0, 0.9), 2.4)).rounded(), height: height) }
            var rows: [Range<Int>] = [], start = 0, width: CGFloat = 0, widest: CGFloat = 0
            for (i, card) in sizes.enumerated() {
                let next = i == start ? card.width : width + Self.spacing + card.width
                if i > start, next + padding * 2 > area.width {
                    rows.append(start..<i)
                    (start, width) = (i, card.width)
                } else { width = next }
                widest = max(widest, width)
            }
            if start < sizes.count { rows.append(start..<sizes.count) }
            let lines = CGFloat(rows.count)
            let size = CGSize(width: widest + padding * 2, height: lines * (height + Self.title) + max(0, lines - 1) * Self.spacing + padding * 2)
            if size.height <= area.height || height <= 50 {
                (self.rows, self.sizes, self.size) = (rows, sizes, size)
                return
            }
            height -= 10
        }
    }
}
