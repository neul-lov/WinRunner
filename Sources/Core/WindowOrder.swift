/// 맥에 다녀온 뒤 창을 쓰던 순서로 되돌릴 때 쓰는 계산. 순서는 모두 앞에서 뒤다.
public enum WindowOrder {
    /// 맨 앞으로 가져올 다음 창. 이것을 되풀이하면 쓰던 순서가 된다. 이미 맞으면 nil이다.
    /// 뒤쪽의 이미 맞는 창은 건드리지 않아 화면이 덜 깜빡인다. 어느 한쪽에만 있는 창은 무시한다.
    public static func nextToRaise<T: Hashable>(wanted: [T], current: [T]) -> T? {
        var position: [T: Int] = [:]
        for (i, window) in current.enumerated() where position[window] == nil { position[window] = i }
        var front = Int.max
        for window in wanted.reversed() {
            guard let i = position[window] else { continue }
            if i > front { return window }
            front = i
        }
        return nil
    }

    /// 도우미가 다시 알려 준 창을 작업 표시줄에 있던 순서로 놓는다. 처음 보는 창은 뒤에 붙인다.
    public static func keep<T: Hashable>(_ old: [T], _ new: [T]) -> [T] {
        let live = Set(new), known = Set(old)
        return old.filter(live.contains) + new.filter { !known.contains($0) }
    }
}
