import Foundation

// MARK: - 副露（吃碰杠）

public enum KongKind: String, Codable, Sendable, Hashable {
    case exposed    // 明杠（直杠）：别人打出，自己有三张
    case added      // 补杠（加杠/弯杠）：已碰再摸到第四张
    case concealed  // 暗杠：自己摸齐四张
}

public enum MeldKind: Codable, Sendable, Hashable {
    case chi
    case pong
    case kong(KongKind)

    public var isKong: Bool { if case .kong = self { return true }; return false }
}

public struct Meld: Codable, Sendable, Hashable, Identifiable {
    public var kind: MeldKind
    public var tiles: [Tile]
    /// 从别人那里拿来的那张（暗杠为 nil）。
    public var claimed: Tile?
    /// 被吃/碰/杠的那一家座位号。
    public var fromSeat: Int?

    public var id: Int { tiles.map(\.id).min() ?? -1 }

    public init(kind: MeldKind, tiles: [Tile], claimed: Tile?, fromSeat: Int?) {
        self.kind = kind
        self.tiles = tiles.sorted { $0.kind == $1.kind ? $0.id < $1.id : $0.kind < $1.kind }
        self.claimed = claimed
        self.fromSeat = fromSeat
    }

    public var baseKind: TileKind { tiles.map(\.kind).min()! }
    public var isConcealed: Bool { kind == .kong(.concealed) }
    public var isTripletLike: Bool { kind != .chi }

    public var asBlock: Block {
        switch kind {
        case .chi: return .sequence(baseKind)
        case .pong: return .triplet(baseKind)
        case .kong: return .kong(baseKind)
        }
    }
}

// MARK: - 拆牌结果

/// 手牌拆解出来的一个“面子”或“将”。
public enum Block: Hashable, Sendable, Codable {
    case sequence(TileKind)  // 顺子，记录最小那张
    case triplet(TileKind)   // 刻子
    case kong(TileKind)      // 杠
    case pair(TileKind)      // 将（对子）

    public var kinds: [TileKind] {
        switch self {
        case .sequence(let k): return [k, TileKind(k.index + 1), TileKind(k.index + 2)]
        case .triplet(let k): return [k, k, k]
        case .kong(let k): return [k, k, k, k]
        case .pair(let k): return [k, k]
        }
    }

    public var base: TileKind {
        switch self {
        case .sequence(let k), .triplet(let k), .kong(let k), .pair(let k): return k
        }
    }

    public var isTripletOrKong: Bool {
        switch self {
        case .triplet, .kong: return true
        default: return false
        }
    }

    public var isSequence: Bool { if case .sequence = self { return true }; return false }
}

/// 一种标准型（4 面子 + 1 将）拆法。只包含暗手部分；副露另算。
public struct Decomposition: Hashable, Sendable, Codable {
    public var pair: TileKind
    public var sets: [Block]

    public init(pair: TileKind, sets: [Block]) {
        self.pair = pair
        self.sets = sets.sorted { $0.base.index == $1.base.index ? "\($0)" < "\($1)" : $0.base < $1.base }
    }
}

public enum WinShape: Hashable, Sendable, Codable {
    case standard(Decomposition)
    case sevenPairs(quads: Int)
    case thirteenOrphans
    /// 国标：全不靠 / 七星不靠（sevenHonors = 东南西北中发白齐全）
    case knitted(sevenHonors: Bool)
    /// 国标：组合龙 + 一组面子 + 一对将（拆出来的剩余部分放在 Decomposition）
    case knittedStraight(Decomposition)
}

// MARK: - 分析器

public enum HandAnalyzer {

    @inline(__always) static func isNumberedIndex(_ i: Int) -> Bool { i < 27 }
    @inline(__always) static func rankOf(_ i: Int) -> Int { i % 9 + 1 }
    @inline(__always) static func suitBase(_ i: Int) -> Int { (i / 9) * 9 }

    // MARK: 胡牌判定

    /// 剩余的牌（含癞子）能否全部组成面子。
    static func canFormSets(_ c: inout [Int], _ jokers: Int, from start: Int = 0) -> Bool {
        var i = start
        while i < 34 && c[i] == 0 { i += 1 }
        if i == 34 { return jokers % 3 == 0 }
        let n = c[i]
        // 刻子
        let useN = min(n, 3)
        let needJ = 3 - useN
        if needJ <= jokers {
            c[i] -= useN
            let ok = canFormSets(&c, jokers - needJ, from: i)
            c[i] += useN
            if ok { return true }
        }
        // 顺子（i 是剩下最小的一张，比它小的位置只能用癞子补）
        if isNumberedIndex(i) {
            let r = rankOf(i)
            let base = suitBase(i)
            for startRank in max(1, r - 2)...min(r, 7) {
                var need = 0
                var used: [Int] = []
                for k in 0..<3 {
                    let idx = base + startRank - 1 + k
                    if idx == i || (idx > i && c[idx] > 0) { used.append(idx) } else { need += 1 }
                }
                if need <= jokers {
                    for u in used { c[u] -= 1 }
                    let ok = canFormSets(&c, jokers - need, from: i)
                    for u in used { c[u] += 1 }
                    if ok { return true }
                }
            }
        }
        return false
    }

    /// 标准型能否胡（面子数由张数决定，副露不在 counts 里）。
    public static func isStandardWin(_ counts: TileCounts, jokers: Int) -> Bool {
        let total = counts.total + jokers
        guard total % 3 == 2 else { return false }
        var c = counts.c
        // 两张癞子做将
        if jokers >= 2 && canFormSets(&c, jokers - 2) { return true }
        for i in 0..<34 where c[i] > 0 {
            if c[i] >= 2 {
                c[i] -= 2
                let ok = canFormSets(&c, jokers)
                c[i] += 2
                if ok { return true }
            }
            if jokers >= 1 {
                c[i] -= 1
                let ok = canFormSets(&c, jokers - 1)
                c[i] += 1
                if ok { return true }
            }
        }
        return false
    }

    /// 七对：返回其中“四张一样”的组数（龙七对/豪华七对用），不成立返回 nil。
    public static func sevenPairs(_ counts: TileCounts, jokers: Int, allowFour: Bool) -> Int? {
        guard counts.total + jokers == 14 else { return nil }
        var odd = 0
        var quads = 0
        for x in counts.c where x > 0 {
            if x >= 3 {
                // 不允许四张一样时，三张/四张都凑不成七个不同的对子
                if !allowFour { return nil }
                quads += 1   // 四张，或三张 + 一个癞子补成四张，都算“根”
            }
            if x % 2 == 1 { odd += 1 }
        }
        // 每个单张需要一个癞子配对；剩下的癞子两两成对
        guard odd <= jokers else { return nil }
        return quads
    }

    /// 十三幺。
    public static func isThirteenOrphans(_ counts: TileCounts, jokers: Int) -> Bool {
        guard counts.total + jokers == 14 else { return false }
        var missing = 0
        var hasPair = false
        for k in TileKind.terminalsAndHonors {
            let x = counts[k]
            if x == 0 { missing += 1 }
            if x >= 2 { hasPair = true }
        }
        let others = counts.total - TileKind.terminalsAndHonors.reduce(0) { $0 + counts[$1] }
        if others > 0 { return false }
        let need = missing + (hasPair ? 0 : 1)
        return need <= jokers
    }

    /// 列出所有标准型拆法（算番时挑最大的一种）。
    public static func decompositions(_ counts: TileCounts, jokers: Int, wildKind: TileKind?, limit: Int = 128) -> [Decomposition] {
        var results = Set<Decomposition>()
        var c = counts.c
        let total = counts.total + jokers
        guard total % 3 == 2 else { return [] }

        func collect(_ pair: TileKind, _ j: Int) {
            var sets: [Block] = []
            enumerateSets(&c, j, from: 0, &sets, wildKind: wildKind) { found in
                if results.count < limit { results.insert(Decomposition(pair: pair, sets: found)) }
            }
        }
        for i in 0..<34 where c[i] > 0 {
            if c[i] >= 2 { c[i] -= 2; collect(TileKind(i), jokers); c[i] += 2 }
            if jokers >= 1 { c[i] -= 1; collect(TileKind(i), jokers - 1); c[i] += 1 }
        }
        if jokers >= 2 {
            // 两张癞子做将：将的种类无关紧要，记成癞子本身
            collect(wildKind ?? TileKind.red, jokers - 2)
        }
        return Array(results)
    }

    static func enumerateSets(_ c: inout [Int], _ jokers: Int, from start: Int, _ acc: inout [Block],
                              wildKind: TileKind?, _ emit: ([Block]) -> Void) {
        var i = start
        while i < 34 && c[i] == 0 { i += 1 }
        if i == 34 {
            if jokers % 3 == 0 {
                var out = acc
                for _ in 0..<(jokers / 3) { out.append(.triplet(wildKind ?? .red)) }
                emit(out)
            }
            return
        }
        let n = c[i]
        let useN = min(n, 3)
        let needJ = 3 - useN
        if needJ <= jokers {
            c[i] -= useN
            acc.append(.triplet(TileKind(i)))
            enumerateSets(&c, jokers - needJ, from: i, &acc, wildKind: wildKind, emit)
            acc.removeLast()
            c[i] += useN
        }
        if isNumberedIndex(i) {
            let r = rankOf(i)
            let base = suitBase(i)
            for startRank in max(1, r - 2)...min(r, 7) {
                var need = 0
                var used: [Int] = []
                for k in 0..<3 {
                    let idx = base + startRank - 1 + k
                    if idx == i || (idx > i && c[idx] > 0) { used.append(idx) } else { need += 1 }
                }
                if need <= jokers {
                    for u in used { c[u] -= 1 }
                    acc.append(.sequence(TileKind(base + startRank - 1)))
                    enumerateSets(&c, jokers - need, from: i, &acc, wildKind: wildKind, emit)
                    acc.removeLast()
                    for u in used { c[u] += 1 }
                }
            }
        }
    }

    /// 所有可胡的牌型（不含番数判断）。
    public static func winShapes(_ counts: TileCounts, jokers: Int, meldCount: Int,
                                 rules: RuleSet, wildKind: TileKind?) -> [WinShape] {
        var shapes: [WinShape] = []
        for d in decompositions(counts, jokers: jokers, wildKind: wildKind) {
            shapes.append(.standard(d))
        }
        if meldCount == 0 {
            if rules.sevenPairs, let q = sevenPairs(counts, jokers: jokers, allowFour: rules.sevenPairsAllowsFourOfKind) {
                shapes.append(.sevenPairs(quads: q))
            }
            if rules.thirteenOrphans && isThirteenOrphans(counts, jokers: jokers) {
                shapes.append(.thirteenOrphans)
            }
            if rules.guobiaoSpecials, jokers == 0, let h = knitted(counts) {
                shapes.append(.knitted(sevenHonors: h))
            }
        }
        if rules.guobiaoSpecials && jokers == 0 && meldCount <= 1 {
            for d in knittedStraightDecompositions(counts) { shapes.append(.knittedStraight(d)) }
        }
        return shapes
    }

    // MARK: 国标特殊牌型

    /// 六种“147/258/369 分属三门”的组合龙排列。
    public static let knitPatterns: [[TileKind]] = {
        let perms = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
        let suits: [Suit] = [.wan, .tiao, .tong]
        return perms.map { p in
            (0..<3).flatMap { k in [1 + k, 4 + k, 7 + k].map { TileKind(suits[p[k]], $0) } }
        }
    }()

    static let honorKinds: [TileKind] = (27..<34).map(TileKind.init)

    /// 全不靠：14 张互不相同，数牌全部落在某一种组合龙排列里，其余是字牌。返回是否七字齐全。
    public static func knitted(_ counts: TileCounts) -> Bool? {
        guard counts.total == 14, counts.c.allSatisfy({ $0 <= 1 }) else { return nil }
        let present = (0..<34).filter { counts.c[$0] == 1 }.map(TileKind.init)
        for pat in knitPatterns {
            let allowed = Set(pat + honorKinds)
            if present.allSatisfy({ allowed.contains($0) }) {
                return honorKinds.allSatisfy { counts[$0] == 1 }
            }
        }
        return nil
    }

    /// 组合龙：九张组合龙 + 剩下组成 1 组面子 + 1 对将（含副露时剩下只要一对将）。
    public static func knittedStraightDecompositions(_ counts: TileCounts) -> [Decomposition] {
        var out: [Decomposition] = []
        for pat in knitPatterns where pat.allSatisfy({ counts[$0] >= 1 }) {
            var rest = counts
            for k in pat { rest[k] -= 1 }
            let n = rest.total
            if n == 2 {
                if let i = rest.c.firstIndex(of: 2) { out.append(Decomposition(pair: TileKind(i), sets: [])) }
            } else if n == 5 {
                out += decompositions(rest, jokers: 0, wildKind: nil)
            }
        }
        return out
    }

    public static func isWinning(_ counts: TileCounts, jokers: Int, meldCount: Int, rules: RuleSet) -> Bool {
        if isStandardWin(counts, jokers: jokers) { return true }
        if meldCount == 0 {
            if rules.sevenPairs && sevenPairs(counts, jokers: jokers, allowFour: rules.sevenPairsAllowsFourOfKind) != nil { return true }
            if rules.thirteenOrphans && isThirteenOrphans(counts, jokers: jokers) { return true }
            if rules.guobiaoSpecials && jokers == 0 && knitted(counts) != nil { return true }
        }
        if rules.guobiaoSpecials && jokers == 0 && meldCount <= 1 && !knittedStraightDecompositions(counts).isEmpty { return true }
        return false
    }

    // MARK: 向听数

    /// 标准型向听数（-1 = 已胡，0 = 听牌）。不含癞子。
    public static func regularShanten(_ counts: [Int], called: Int, targetSets: Int = 4) -> Int {
        var c = counts
        var best = targetSets * 2
        func dfs(_ start: Int, _ m: Int, _ t: Int, _ hasPair: Bool) {
            var i = start
            while i < 34 && c[i] == 0 { i += 1 }
            if i >= 34 {
                let mm = m + called
                let tt = min(t, max(0, targetSets - mm))
                let s = targetSets * 2 - 2 * mm - tt - (hasPair ? 1 : 0)
                if s < best { best = s }
                return
            }
            let num = isNumberedIndex(i)
            let r = rankOf(i)
            // 面子
            if c[i] >= 3 {
                c[i] -= 3; dfs(i, m + 1, t, hasPair); c[i] += 3
            }
            if num && r <= 7 && c[i + 1] > 0 && c[i + 2] > 0 {
                c[i] -= 1; c[i + 1] -= 1; c[i + 2] -= 1
                dfs(i, m + 1, t, hasPair)
                c[i] += 1; c[i + 1] += 1; c[i + 2] += 1
            }
            // 将
            if !hasPair && c[i] >= 2 {
                c[i] -= 2; dfs(i, m, t, true); c[i] += 2
            }
            // 搭子
            if m + called + t < targetSets {
                if c[i] >= 2 {
                    c[i] -= 2; dfs(i, m, t + 1, hasPair); c[i] += 2
                }
                if num && r <= 8 && c[i + 1] > 0 {
                    c[i] -= 1; c[i + 1] -= 1; dfs(i, m, t + 1, hasPair); c[i] += 1; c[i + 1] += 1
                }
                if num && r <= 7 && c[i + 2] > 0 {
                    c[i] -= 1; c[i + 2] -= 1; dfs(i, m, t + 1, hasPair); c[i] += 1; c[i + 2] += 1
                }
            }
            // 孤张：跳过这一种剩下的全部
            let saved = c[i]
            c[i] = 0
            dfs(i + 1, m, t, hasPair)
            c[i] = saved
        }
        dfs(0, 0, 0, false)
        return best
    }

    public static func sevenPairsShanten(_ counts: [Int], allowFour: Bool) -> Int {
        var pairs = 0
        var kinds = 0
        for x in counts where x > 0 {
            kinds += 1
            pairs += allowFour ? x / 2 : (x >= 2 ? 1 : 0)
        }
        pairs = min(pairs, 7)
        var s = 6 - pairs
        if !allowFour && kinds < 7 { s += 7 - kinds }
        return s
    }

    /// 全不靠向听：14 张里能凑进某一种不靠组合的不同种牌越多越近。
    public static func knittedShanten(_ counts: [Int]) -> Int {
        var best = 13
        for pat in knitPatterns {
            let useful = (pat + honorKinds).filter { counts[$0.index] > 0 }.count
            best = min(best, 13 - min(useful, 14))
        }
        return best
    }

    public static func thirteenOrphansShanten(_ counts: [Int]) -> Int {
        var unique = 0
        var pair = false
        for k in TileKind.terminalsAndHonors {
            let x = counts[k.index]
            if x > 0 { unique += 1 }
            if x >= 2 { pair = true }
        }
        return 13 - unique - (pair ? 1 : 0)
    }

    /// 综合向听数：各种可胡牌型取最小，再减去癞子数量（每张癞子顶一张有效牌）。
    public static func shanten(_ counts: TileCounts, jokers: Int, meldCount: Int, rules: RuleSet) -> Int {
        var s = regularShanten(counts.c, called: meldCount, targetSets: rules.handSize / 3)
        if meldCount == 0 && rules.handSize == 13 {
            if rules.sevenPairs { s = min(s, sevenPairsShanten(counts.c, allowFour: rules.sevenPairsAllowsFourOfKind)) }
            if rules.thirteenOrphans { s = min(s, thirteenOrphansShanten(counts.c)) }
            if rules.guobiaoSpecials { s = min(s, knittedShanten(counts.c)) }
        }
        return max(-1, s - jokers)
    }

    /// 听哪些牌（手牌张数应为 3n+1）。
    public static func waits(_ counts: TileCounts, jokers: Int, meldCount: Int, rules: RuleSet,
                             candidates: [TileKind], excludeSuit: Suit? = nil) -> [TileKind] {
        var out: [TileKind] = []
        var c = counts
        for k in candidates where !k.isFlower {
            if let ex = excludeSuit, k.suit == ex { continue }
            c[k] += 1
            if isWinning(c, jokers: jokers, meldCount: meldCount, rules: rules) { out.append(k) }
            c[k] -= 1
        }
        return out
    }
}
