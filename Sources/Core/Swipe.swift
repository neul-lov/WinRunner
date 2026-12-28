import Foundation

/// 트랙패드 두 손가락 쓸기 한 번. 거리는 손가락이 움직인 방향이며 오른쪽이 양수다.
public struct Swipe: Sendable {
    public private(set) var x = 0.0
    private var y = 0.0

    public init() {}

    public mutating func add(_ dx: Double, _ dy: Double) {
        x += dx
        y += abs(dy)
    }

    /// 위아래로 더 많이 움직였으면 쓸어넘기기가 아니라 스크롤이다.
    public func passed(_ distance: Double) -> Bool { abs(x) >= distance && abs(x) > 2 * y }
}
