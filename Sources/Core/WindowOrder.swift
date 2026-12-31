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

    /// 창 하나가 두 번 나오면 앞의 것만 남긴다. 전체 화면 창이 둘이면 짝을 잘못 지어 같은 창이 두 번 나올 수 있다.
    public static func unique<T: Hashable>(_ list: [(id: T, number: Int)]) -> [(id: T, number: Int)] {
        var seen = Set<T>()
        return list.filter { seen.insert($0.id).inserted }
    }

    /// 화면에 있는 창 번호를 아는 창과 잇는다. 전체 화면 게임이 떠 있는 동안에는 새 짝을 짓지 않으므로
    /// 화면을 채운 번호(covering) 가운데 맨 앞의 것을 게임으로 본다. 그 번호의 짝을 이미 알면 그대로 둔다.
    public static func match<T: Hashable>(_ numbers: [Int], known: [Int: T], games: [T], covering: [Int]) -> [(id: T, number: Int)] {
        var ids = known
        if let number = covering.first, ids[number].map(games.contains) != true {
            let paired = Set(numbers.compactMap { known[$0] })
            if let game = games.first(where: { !paired.contains($0) }) ?? games.first { ids[number] = game }
        }
        return unique(numbers.compactMap { number in ids[number].map { (id: $0, number: number) } })
    }

    /// 도우미가 다시 알려 준 창을 작업 표시줄에 있던 순서로 놓는다. 처음 보는 창은 뒤에 붙인다.
    public static func keep<T: Hashable>(_ old: [T], _ new: [T]) -> [T] {
        let live = Set(new), known = Set(old)
        return old.filter(live.contains) + new.filter { !known.contains($0) }
    }
}
