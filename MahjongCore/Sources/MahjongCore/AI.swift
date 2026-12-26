import Foundation

/// AI 性格：同样的算法，不同的人打法不一样。
public struct AIPersonality: Sendable, Hashable {
    public var name: String
    /// 进攻欲望：越高越爱碰吃、越晚收手。
    public var aggression: Double
    /// 防守意识：越高越早弃胡打安全牌。
    public var caution: Double
    /// 做大牌倾向：清一色、对对胡。
    public var greed: Double
    /// 思考速度倍率（1 = 普通）。
    public var tempo: Double

    public init(name: String, aggression: Double, caution: Double, greed: Double, tempo: Double) {
        self.name = name
        self.aggression = aggression
        self.caution = caution
        self.greed = greed
        self.tempo = tempo
    }

    public static let presets: [AIPersonality] = [
        AIPersonality(name: "稳健型", aggression: 0.35, caution: 0.85, greed: 0.3, tempo: 1.15),
        AIPersonality(name: "进攻型", aggression: 0.85, caution: 0.35, greed: 0.45, tempo: 0.8),
        AIPersonality(name: "大牌型", aggression: 0.55, caution: 0.55, greed: 0.9, tempo: 1.0),
    ]
}

public struct MahjongAI: Sendable {
    public var personality: AIPersonality

    public init(personality: AIPersonality) { self.personality = personality }

    // MARK: - 工具

    struct HandInfo {
        var counts: TileCounts
        var jokers: Int
        var meldCount: Int
    }

    func info(_ tiles: [Tile], view: PlayerView, extraMelds: Int = 0) -> HandInfo {
        let wild = view.wildKind
        var kinds = tiles.map(\.kind).filter { $0 != wild }
        if let miss = view.missingSuits[view.seat] { kinds = kinds.filter { $0.suit != miss } }
        kinds = kinds.filter { !view.rules.loneKongKinds.contains($0) }
        if view.rules.scoring == .guiyang {          // 贵阳要缺一门：副露里没有、手里最弱的那门当没有
            let inMelds = Set(view.melds[view.seat].map(\.baseKind.suit))
            let suits = Set(kinds.map(\.suit)).union(inMelds)
            if suits.count == 3, let drop = suits.subtracting(inMelds).min(by: { a, b in
                let x = suitStrength(tiles.filter { $0.kind.suit == a }), y = suitStrength(tiles.filter { $0.kind.suit == b })
                return x == y ? a.rawValue < b.rawValue : x < y }) { kinds = kinds.filter { $0.suit != drop } }
        }
        let jokers = wild.map { w in tiles.filter { $0.kind == w }.count } ?? 0
        return HandInfo(counts: TileCounts(kinds), jokers: jokers,
                        meldCount: view.melds[view.seat].count + extraMelds)
    }

    func shanten(_ h: HandInfo, rules: RuleSet) -> Int {
        HandAnalyzer.shanten(h.counts, jokers: h.jokers, meldCount: h.meldCount, rules: rules)
    }

    /// 摸到哪些牌能让向听数前进；返回总剩余张数。
    func ukeire(_ h: HandInfo, rules: RuleSet, view: PlayerView, visible: [Int]) -> Int {
        let base = shanten(h, rules: rules)
        var total = 0
        var c = h.counts
        let miss = view.missingSuits[view.seat]
        for k in rules.playableKinds where k != view.wildKind && k.suit != miss {
            if !isConnected(k, counts: h.counts) { continue }
            let left = 4 - visible[k.index]
            if left <= 0 { continue }
            c[k] += 1
            let s = HandAnalyzer.shanten(c, jokers: h.jokers, meldCount: h.meldCount, rules: rules)
            c[k] -= 1
            if s < base { total += left }
        }
        return total
    }

    func isConnected(_ k: TileKind, counts: TileCounts) -> Bool {
        if counts[k] > 0 { return true }
        if k.isNumbered {
            for d in -2...2 where d != 0 {
                let r = k.rank + d
                if r >= 1 && r <= 9 && counts[TileKind(k.suit, r)] > 0 { return true }
            }
            if k.isTerminal { return true } // 十三幺用
            return false
        }
        return true // 字牌：七对、十三幺都可能要
    }

    // MARK: - 对手威胁与牌的危险度

    func threat(of seat: Int, view: PlayerView) -> Double {
        if view.hasWon[seat] || seat == view.seat { return 0 }
        if view.ready[seat] { return 1 }             // 报了听 / 立直
        let melds = view.melds[seat].count
        var t = [0.05, 0.2, 0.45, 0.75, 0.95][min(melds, 4)]
        let total = Double(view.rules.tileSet.tileCount)
        let progress = 1 - Double(view.wallRemaining) / max(1, total - 53)
        t += max(0, progress - 0.35) * 0.7
        if view.discards[seat].count >= 9 { t += 0.1 }
        return min(1, t)
    }

    func danger(of kind: TileKind, against seat: Int, view: PlayerView, visible: [Int]) -> Double {
        // 四川：对方定缺的那门花色，他不可能胡
        if let miss = view.missingSuits[seat], kind.suit == miss { return 0 }
        if kind == view.wildKind || !view.rules.allowDiscardWin { return 0 }
        if view.rules.scoring == .riichi, view.discards[seat].contains(where: { $0.kind == kind }) { return 0 }     // 现物
        let left = 4 - visible[kind.index]
        if left <= 0 { return 0.02 }
        var d: Double
        if kind.isHonor {
            d = [0.0, 0.15, 0.35, 0.55][min(left, 3)]
        } else {
            let r = kind.rank
            d = (r == 1 || r == 9) ? 0.4 : (r == 2 || r == 8) ? 0.6 : 0.85
            if left == 1 { d *= 0.5 }
        }
        // 他自己打过的牌：中式规则没有振听，但说明当时没在听这张
        if view.discards[seat].contains(where: { $0.kind == kind }) { d *= 0.35 }
        // 对方副露全是同一门花色：疑似做清一色
        let meldSuits = Set(view.melds[seat].map(\.baseKind.suit).filter(\.isNumbered))
        if view.melds[seat].count >= 2 && meldSuits.count == 1 {
            d *= kind.suit == meldSuits.first ? 1.6 : 0.4
        }
        return d
    }

    // MARK: - 各地的特殊要求

    /// 这手牌真正能胡的张数：按这种玩法的全部条件（二五八将、三门齐、起胡番……）算，还要去掉已经看得到的。
    func liveWaits(_ rest: [Tile], view: PlayerView, visible: [Int], assumeReady: Bool = false) -> Int {
        let me = view.seat, r = view.rules
        var n = 0
        let nat = TileCounts(rest.map(\.kind).filter { $0 != view.wildKind }), j = rest.filter { $0.kind == view.wildKind }.count
        for k in r.playableKinds where k.suit != view.missingSuits[me] {
            let left = 4 - visible[k.index]
            if left <= 0 { continue }
            var ok = false
            if r.scoring != .changsha {            // 先看牌型成不成，便宜；长沙将将胡不用成牌，跳过
                var c2 = nat, j2 = j
                if k == view.wildKind { j2 += 1 } else { c2[k] += 1 }
                if !HandAnalyzer.isWinning(c2, jokers: j2, meldCount: view.melds[me].count, rules: r) { continue }
            }
            for own in r.allowDiscardWin ? [false, true] : [true] where !ok {
                var c = WinContext(rules: r, concealed: rest.map(\.kind) + [k], melds: view.melds[me], winningTile: k, selfDraw: own)
                c.wildKind = view.wildKind; c.missingSuit = view.missingSuits[me]
                c.seatWind = view.seatWinds[me]; c.roundWind = view.roundWind; c.flowers = view.flowers[me].map(\.kind)
                c.ready = assumeReady || view.ready[me]; c.isDealer = view.dealer == me; c.loneKongs = view.loneKongs[me].map(\.kind)
                ok = Scorer.evaluate(c) != nil
            }
            if ok { n += left }
        }
        return n
    }

    private func needsOpen(_ r: RuleSet) -> Bool { r.scoring == .wuhan || r.scoring == .dongbei }
    private func picky(_ r: RuleSet) -> Bool {
        [.riichi, .wuhan, .changsha, .dongbei, .guiyang, .guobiao, .wuxi].contains(r.scoring) || r.minFan > 0
    }

    /// 日麻副露以后还有没有役可做。
    private func riichiOpenOK(view: PlayerView, meld: [TileKind], rest: [Tile]) -> Bool {
        let groups = view.melds[view.seat].map { $0.tiles.map(\.kind) } + [meld]
        let value: (TileKind) -> Bool = { $0.suit == .dragon || $0 == view.seatWinds[view.seat] || $0 == view.roundWind }
        if groups.contains(where: { $0[0] == $0[1] && value($0[0]) }) { return true }
        let kinds = rest.map(\.kind)
        if groups.allSatisfy({ $0.allSatisfy { !$0.isTerminalOrHonor } }), kinds.filter(\.isTerminalOrHonor).count <= 2 { return true }
        let suits = Dictionary(grouping: (groups.flatMap { $0 } + kinds).filter(\.isNumbered), by: \.suit)
        return suits.values.map(\.count).reduce(0, +) - (suits.values.map(\.count).max() ?? 0) <= 1
    }

    // MARK: - 换三张 / 定缺

    public func chooseExchange(view: PlayerView) -> [Tile] {
        let suits = view.rules.tileSet.suitsPresent
        let groups = suits.map { s in view.hand.filter { $0.kind.suit == s } }.filter { $0.count >= 3 }
        guard let weakest = groups.min(by: { suitStrength($0) < suitStrength($1) }) else {
            return Array(view.hand.prefix(3))
        }
        // 留下连得最好的，换掉最孤立的三张
        let scored = weakest.map { t -> (Tile, Int) in
            let c = TileCounts(weakest.map(\.kind))
            var s = c[t.kind] * 3
            for d in [-2, -1, 1, 2] {
                let r = t.kind.rank + d
                if r >= 1 && r <= 9 { s += c[TileKind(t.kind.suit, r)] * (abs(d) == 1 ? 2 : 1) }
            }
            return (t, s)
        }
        return scored.sorted { $0.1 < $1.1 }.prefix(3).map(\.0)
    }

    func suitStrength(_ tiles: [Tile]) -> Double {
        let c = TileCounts(tiles.map(\.kind))
        var s = Double(tiles.count) * 2
        for i in 0..<34 where c.c[i] >= 2 { s += 1.5 }
        for i in 0..<33 where i % 9 < 8 && c.c[i] > 0 && c.c[i + 1] > 0 { s += 1 }
        return s
    }

    public func chooseMissingSuit(view: PlayerView) -> Suit {
        let suits = view.rules.tileSet.suitsPresent
        return suits.min { a, b in
            suitStrength(view.hand.filter { $0.kind.suit == a }) < suitStrength(view.hand.filter { $0.kind.suit == b })
        } ?? .wan
    }

    // MARK: - 出牌

    public struct DiscardScore: Sendable {
        public let tile: Tile
        public let shanten: Int
        public let ukeire: Int
        public let danger: Double
        public let score: Double
    }

    public func rankDiscards(view: PlayerView, options: TurnOptions) -> [DiscardScore] {
        let rules = view.rules
        let visible = view.visibleCounts
        let hand = view.hand
        let candidates = Dictionary(grouping: hand.filter { options.discardable.contains($0.id) }, by: \.kind)
            .compactMap { $0.value.max(by: { $0.id < $1.id }) }

        // 场上威胁
        let threats = (0..<4).map { threat(of: $0, view: view) }
        let maxThreat = threats.max() ?? 0

        // 牌型倾向：某门花色特别多就往清一色做
        let suitCounts = Dictionary(grouping: hand.map(\.kind).filter(\.isNumbered), by: \.suit).mapValues(\.count)
        let meldSuits = Set(view.melds[view.seat].map(\.baseKind.suit))
        let dominant = suitCounts.max { $0.value < $1.value }
        let goFlush = (dominant.map { Double($0.value) >= 9 - personality.greed * 2 } ?? false)
            && meldSuits.subtracting([dominant!.key]).filter(\.isNumbered).isEmpty

        var results: [DiscardScore] = []
        for t in candidates {
            var rest = hand
            rest.removeAll { $0.id == t.id }
            let h = info(rest, view: view)
            let s = shanten(h, rules: rules)
            let u = ukeire(h, rules: rules, view: view, visible: visible)
            var d = 0.0
            for o in 0..<4 where threats[o] > 0 {
                d = max(d, danger(of: t.kind, against: o, view: view, visible: visible) * threats[o])
            }
            var score = Double(-s) * 1000 + Double(u) * 12

            if s <= 0, picky(rules) {            // 看着听了，其实胡不了，等于没听
                let live = liveWaits(rest, view: view, visible: visible, assumeReady: options.readyDiscards.contains(t.id))
                score += live == 0 ? -900 : Double(live) * 15
            }
            if rules.scoring == .dongbei {       // 三门齐、有幺九
                let all = rest.map(\.kind) + view.melds[view.seat].flatMap { $0.tiles.map(\.kind) }
                if Set(all.filter(\.isNumbered).map(\.suit)).count < 3 { score -= 1500 }
                if !all.contains(where: \.isTerminalOrHonor) { score -= 900 }
            }
            if rules.scoring == .wuxi, t.kind.isHonor, h.counts[t.kind] >= 1 { score -= 30 }          // 无锡：字牌成刻有花，对子先留着
            // 癞子绝不随便打
            if t.kind == view.wildKind { score -= 5000 }
            // 字牌、幺九孤张先打
            if t.kind.isHonor && h.counts[t.kind] == 0 { score += 6 }
            if t.kind.isTerminal { score += 3 }
            // 做清一色：别的花色先走
            if goFlush, let dom = dominant?.key {
                if t.kind.isNumbered && t.kind.suit != dom { score += 120 * personality.greed }
                if t.kind.suit == dom { score -= 60 * personality.greed }
            }
            // 防守：自己离听牌越远、对手越像听牌，越重视安全
            let ownDistance = Double(max(0, s))
            let defenseWeight = personality.caution * maxThreat * (0.6 + ownDistance * 0.9) * 900
            score -= d * defenseWeight
            results.append(DiscardScore(tile: t, shanten: s, ukeire: u, danger: d, score: score))
        }
        return results.sorted { $0.score > $1.score }
    }

    public func chooseTurn(view: PlayerView, options: TurnOptions) -> PlayerDecision {
        if options.canSelfWin { return .selfWin }
        let rules = view.rules
        if let k = rules.loneKongKinds.first(where: options.kongKinds.contains) { return .kong(k) }          // 红中摸到就杠
        if rules.scoring == .wuhan, let w = view.wildKind, options.kongKinds.contains(w), view.hand.filter({ $0.kind == w }).count >= 2 { return .kong(w) }
        if !options.readyDiscards.isEmpty {
            let visible = view.visibleCounts
            let ranked = rankDiscards(view: view, options: options).filter { options.readyDiscards.contains($0.tile.id) }
            if let b = ranked.max(by: { x, y in
                let f: (Tile) -> Int = { t in liveWaits(view.hand.filter { $0.id != t.id }, view: view, visible: visible, assumeReady: true) }
                return f(x.tile) < f(y.tile) }), rules.ready == .required || view.wallRemaining > 6 { return .ready(b.tile) }
        }
        if rules.scoring == .hangzhou, personality.greed > 0.6, view.wallRemaining > 12, let w = view.wildKind,       // 财飘：爆头了还有多的财神，敢飘的人会飘
           let one = view.hand.first(where: { $0.kind == w && options.discardable.contains($0.id) }) {
            let rest = view.hand.filter { $0.id != one.id }
            var c = WinContext(rules: rules, concealed: rest.map(\.kind) + [.east], melds: view.melds[view.seat], winningTile: .east, selfDraw: true)
            c.wildKind = w
            if rest.contains(where: { $0.kind == w }), Scorer.isBaoTou(c) { return .discard(one) }
        }
        // 杠：不让向听数变差就杠
        for k in options.kongKinds where k != view.wildKind {
            let before = shanten(info(view.hand, view: view), rules: rules)
            var rest = view.hand
            let isAdded = view.melds[view.seat].contains { $0.kind == .pong && $0.baseKind == k }
            rest.removeAll { $0.kind == k }
            let after = shanten(info(rest, view: view, extraMelds: isAdded ? 0 : 1), rules: rules)
            if after <= before { return .kong(k) }
        }
        let ranked = rankDiscards(view: view, options: options)
        guard let best = ranked.first else {
            return .discard(view.hand.first { options.discardable.contains($0.id) } ?? view.hand[0])
        }
        return .discard(best.tile)
    }

    // MARK: - 吃碰杠

    public func chooseClaim(view: PlayerView, tile: Tile, options: [ClaimOption]) -> PlayerDecision {
        if options.contains(.win) { return .claim(.win) }
        let rules = view.rules
        let before = info(view.hand, view: view)
        let s0 = shanten(before, rules: rules)

        if options.contains(.kong) {
            var rest = view.hand
            rest.removeAll { $0.kind == tile.kind }
            let s1 = shanten(info(rest, view: view, extraMelds: 1), rules: rules)
            if rules.scoring != .riichi, s1 <= s0 || rules.scoring == .sichuan { return .claim(.kong) }
        }
        if options.contains(.pong) {
            let s1 = bestShantenAfterClaim(view: view, remove: [tile.kind, tile.kind])
            let pairs = before.counts.c.filter { $0 >= 2 }.count
            let mayOpen = rules.scoring != .riichi || riichiOpenOK(view: view, meld: [tile.kind, tile.kind, tile.kind], rest: view.hand.filter { $0.kind != tile.kind })
            if !mayOpen { return .pass }
            if needsOpen(rules), !view.melds[view.seat].contains(where: { !$0.isConcealed }), s1 <= s0 { return .claim(.pong) }
            let valueTile = tile.kind.suit == .dragon || tile.kind == view.seatWinds[view.seat] || tile.kind == view.roundWind
            if s1 < s0 { return .claim(.pong) }
            if s1 == s0 && (pairs >= 4 || (valueTile && rules.scoring == .cantonese) || (tile.kind.isHonor && rules.scoring == .wuxi)) && personality.aggression > 0.3 {
                return .claim(.pong)
            }
        }
        for opt in options {
            if case .chi(let start) = opt {
                let need = (start.rank..<(start.rank + 3)).map { TileKind(start.suit, $0) }.filter { $0 != tile.kind }
                let s1 = bestShantenAfterClaim(view: view, remove: need)
                if rules.scoring == .riichi, !riichiOpenOK(view: view, meld: [start, TileKind(start.index + 1), TileKind(start.index + 2)], rest: view.hand.filter { !need.contains($0.kind) }) { continue }
                if needsOpen(rules), !view.melds[view.seat].contains(where: { !$0.isConcealed }), s1 <= s0, view.wallRemaining < view.rules.tileSet.tileCount * 6 / 10 { return .claim(opt) }
                if s1 < s0 && (s1 <= 2 || personality.aggression > 0.7) { return .claim(opt) }
            }
        }
        return .pass
    }

    func bestShantenAfterClaim(view: PlayerView, remove: [TileKind]) -> Int {
        var rest = view.hand
        for k in remove {
            if let i = rest.firstIndex(where: { $0.kind == k }) { rest.remove(at: i) }
        }
        var best = 99
        for t in Set(rest.map(\.kind)) {
            var r = rest
            if let i = r.firstIndex(where: { $0.kind == t }) { r.remove(at: i) }
            best = min(best, shanten(info(r, view: view, extraMelds: 1), rules: view.rules))
        }
        return best
    }

    // MARK: - 像真人一样的思考时间

    /// 难决定的牌想得久，一眼就能打的牌出得快。
    public func thinkingSeconds(view: PlayerView, options: TurnOptions?, random: inout SeededRandom) -> Double {
        let jitter = Double(random.next() % 1000) / 1000.0
        var t = 0.55 + jitter * 0.6
        if let o = options {
            let ranked = rankDiscards(view: view, options: o)
            if ranked.count >= 2 {
                let gap = ranked[0].score - ranked[1].score
                if gap < 30 { t += 0.7 + jitter * 0.8 }        // 两张差不多，犹豫一下
                if ranked[0].shanten <= 0 { t += 0.4 }          // 听牌了，慎重
            }
        }
        return t * personality.tempo
    }
}
