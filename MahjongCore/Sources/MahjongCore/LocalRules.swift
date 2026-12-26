import Foundation

// 日本立直、上海敲麻、武汉、长沙、杭州、东北、福州、贵阳、无锡。
// 各地本来就有很多版本，这里每种固定取一套常见打法，具体口径写在每个预设的注释和规则页里。

public extension RuleSet {
    /// 日本立直：136 张，四人，东风起；无赤宝牌、无途中流局，食断可以，一炮可双响。
    static var riichi: RuleSet {
        var r = RuleSet(variant: .riichi, name: "日本立直", region: "日本",
                        summary: "136 张 · 立直 · 宝牌 · 一番起和 · 振听",
                        tileSet: TileSetSpec(), scoring: .riichi)
        r.allowChi = true; r.ready = .riichi; r.sevenPairs = true; r.sevenPairsAllowsFourOfKind = false
        r.thirteenOrphans = true; r.minFan = 1; r.deadWallSize = 14
        return r
    }
    /// 上海敲麻：144 张，中发白和 8 张花都算花；听牌必须先敲牌才能胡；
    /// (1 + 花) × 2^番，20 分封顶（一个勒子）；不带七对。
    static var shanghai: RuleSet {
        var r = RuleSet(variant: .shanghai, name: "上海敲麻", region: "上海",
                        summary: "144 张 · 中发白算花 · 先敲牌再胡 · 可吃碰杠 · 封顶勒子",
                        tileSet: TileSetSpec(flowers: true), scoring: .shanghai)
        r.allowChi = true; r.ready = .required; r.flowersAsBonus = true; r.dragonsAsFlowers = true
        r.sevenPairs = false
        return r
    }
    /// 武汉红中赖子杠：120 张；翻一张，下一张是赖子；红中、赖子可以单张开杠；
    /// 必须开口；小胡要二五八将且最多一张赖子当别的用；杠和番数翻倍计分，6 番封顶。
    static var wuhan: RuleSet {
        var r = RuleSet(variant: .wuhan, name: "武汉红中杠", region: "湖北 · 武汉",
                        summary: "120 张 · 翻赖子 · 红中杠 · 必须开口 · 二五八将",
                        tileSet: TileSetSpec(winds: false), scoring: .wuhan)
        r.allowChi = true; r.sevenPairs = false; r.loneKongKinds = [.red]; r.fanCap = 6; r.multipleWinners = false
        return r
    }
    /// 长沙麻将：108 张；小胡要二五八将，大胡乱将；起手胡当场收分；扎两鸟，中谁谁那份翻倍；庄家多一分。
    static var changsha: RuleSet {
        var r = RuleSet(variant: .changsha, name: "长沙麻将", region: "湖南 · 长沙",
                        summary: "108 张 · 二五八将 · 起手胡 · 大小胡 · 扎鸟",
                        tileSet: TileSetSpec(winds: false, dragons: false), scoring: .changsha)
        r.allowChi = true; r.sevenPairs = true; r.openingWins = true; r.horseCount = 2
        return r
    }
    /// 杭州麻将：136 张，白板是财神；只能自摸；爆头、财飘、杠开都翻倍；庄家输赢翻倍，连庄再翻。
    static var hangzhou: RuleSet {
        var r = RuleSet(variant: .hangzhou, name: "杭州麻将", region: "浙江 · 杭州",
                        summary: "136 张 · 白板财神 · 只能自摸 · 爆头 · 财飘",
                        tileSet: TileSetSpec(), scoring: .hangzhou)
        r.allowChi = true; r.wildcard = .fixed(.white); r.allowDiscardWin = false; r.sevenPairs = true; r.multipleWinners = false
        return r
    }
    /// 东北（哈尔滨）：136 张；三门齐、有幺九、有刻子、开过门，报听后才能胡；七对不受这几条限制；第一家报听定宝。
    static var dongbei: RuleSet {
        var r = RuleSet(variant: .dongbei, name: "东北麻将", region: "黑龙江 · 吉林 · 辽宁",
                        summary: "136 张 · 三门齐 · 有幺九 · 有刻子 · 开门报听 · 摸宝",
                        tileSet: TileSetSpec(), scoring: .dongbei)
        r.allowChi = true; r.ready = .required; r.treasure = true; r.fanCap = 6; r.multipleWinners = false
        return r
    }
    /// 福州：144 张，每人 16 张，字牌和花牌都算花；补完花翻一张定金；三金倒、金雀、金龙。
    static var fuzhou: RuleSet {
        var r = RuleSet(variant: .fuzhou, name: "福州麻将", region: "福建 · 福州",
                        summary: "144 张 · 16 张手牌 · 字牌算花 · 开金 · 三金倒",
                        tileSet: TileSetSpec(flowers: true), scoring: .fuzhou)
        r.handSize = 16; r.allowChi = true; r.flowersAsBonus = true; r.dragonsAsFlowers = true; r.windsAsFlowers = true
        r.openGold = true; r.sevenPairs = false; r.multipleWinners = false
        return r
    }
    /// 贵阳捉鸡：108 张；不能吃；胡牌要缺一门；平胡点炮要有杠（通行证）；局末翻鸡，幺鸡、翻牌鸡、冲锋鸡、责任鸡和豆一起算。
    static var guiyang: RuleSet {
        var r = RuleSet(variant: .guiyang, name: "贵阳捉鸡", region: "贵州 · 贵阳",
                        summary: "108 张 · 不能吃 · 缺一门 · 捉鸡 · 通行证",
                        tileSet: TileSetSpec(winds: false, dragons: false), scoring: .guiyang)
        r.allowChi = false; r.sevenPairs = true
        return r
    }
    /// 无锡：144 张，可吃碰杠；自摸要 2 花、点炮要 3 花；花数 × 2^番，30 花封顶（满贯），清一色、七对直接满贯，字一色、清碰、清七对双满贯。
    static var wuxi: RuleSet {
        var r = RuleSet(variant: .wuxi, name: "无锡麻将", region: "江苏 · 无锡",
                        summary: "144 张 · 可吃碰杠 · 自摸 2 花点炮 3 花起胡 · 满贯封顶",
                        tileSet: TileSetSpec(flowers: true), scoring: .wuxi)
        r.allowChi = true; r.flowersAsBonus = true; r.sevenPairs = true
        return r
    }
}

// MARK: - 番型

extension Scorer {
    static func is258(_ k: TileKind) -> Bool { k.isNumbered && [2, 5, 8].contains(k.rank) }
    static func isAllJiang(_ ctx: WinContext) -> Bool { !ctx.allNaturalKinds.isEmpty && ctx.allNaturalKinds.allSatisfy(is258) }

    static func local(_ ctx: WinContext, _ shape: WinShape) -> WinEvaluation? {
        let i = info(ctx, shape), base = ctx.rules.baseScore
        func result(_ items: [FanItem], _ points: Int) -> WinEvaluation {
            let t = items.reduce(0) { $0 + $1.fan }, cap = ctx.rules.fanCap
            return WinEvaluation(items: items, totalFan: t, cappedFan: cap > 0 ? min(cap, t) : t, pointsPerPayer: points, shape: shape)
        }
        let kongs = ctx.melds.filter { $0.kind.isKong }
        var items: [FanItem] = []
        switch ctx.rules.scoring {
        case .shanghai:
            var flowers = ctx.flowers.count
            for b in i.blocks where b.isTripletOrKong && b.base.suit == .wind {
                if case .kong = b { continue }
                flowers += 1
            }
            for m in kongs {
                let wind = m.baseKind.suit == .wind
                flowers += m.isConcealed ? (wind ? 3 : 2) : (wind ? 2 : 1)
            }
            let f = flush(ctx)
            var leZi = false
            if f == .honorsOnly { items.append(FanItem("字一色", 3)); leZi = true }
            if f == .pure { items.append(FanItem("清一色", 2)) }
            if f == .mixed { items.append(FanItem("混一色", 1)) }
            if allTriplets(i) { items.append(FanItem("碰碰胡", 1)); if f == .pure { leZi = true } }
            if ctx.isMenQian { items.append(FanItem("门前清", 1)) }
            if ctx.concealed.count == 2 { items.append(FanItem("大吊车", 1)) }
            if ctx.kongReplacement { items.append(FanItem("杠开", 1)) }
            if ctx.robKong { items.append(FanItem("抢杠", 1)) }
            if ctx.lastTile && ctx.selfDraw { items.append(FanItem("海底捞月", 1)) }
            let fan = items.reduce(0) { $0 + $1.fan }
            let raw = leZi ? 20 : min(20, (1 + flowers) << min(fan, 8))
            if items.isEmpty { items.append(FanItem("平胡", 0)) }
            if flowers > 0 { items.append(FanItem("\(flowers) 花", 0)) }
            if raw == 20 { items.append(FanItem("勒子封顶", 0)) }
            return result(items, raw * base)

        case .wuhan:
            guard !ctx.concealed.contains(.red), ctx.melds.contains(where: { !$0.isConcealed }) else { return nil }
            let f = flush(ctx)
            if f == .pure { items.append(FanItem("清一色", 3)) }
            if isAllJiang(ctx) { items.append(FanItem("将一色", 3)) } else if allTriplets(i) { items.append(FanItem("碰碰胡", 3)) }
            if ctx.concealed.count == 2 && !ctx.selfDraw { items.append(FanItem("全求人", 3)) }
            if ctx.kongReplacement { items.append(FanItem("杠上开花", 3)) }
            if ctx.robKong { items.append(FanItem("抢杠胡", 3)) }
            if ctx.lastTile && ctx.selfDraw { items.append(FanItem("海底捞月", 3)) }
            if items.isEmpty {
                guard ctx.jokers <= 1, let p = i.pair, is258(p) || p == ctx.wildKind else { return nil }
                items.append(FanItem("屁胡", 0))
            }
            if ctx.jokers == 0 { items.append(FanItem("硬胡", 1)) }
            let reds = ctx.loneKongs.filter { $0 == .red }.count, lai = ctx.loneKongs.count - reds
            if reds > 0 { items.append(FanItem("红中杠 ×\(reds)", reds)) }
            if lai > 0 { items.append(FanItem("赖子杠 ×\(lai)", lai * 2)) }
            let ming = kongs.filter { !$0.isConcealed }.count, an = kongs.count - ming
            if ming > 0 { items.append(FanItem("明杠 ×\(ming)", ming)) }
            if an > 0 { items.append(FanItem("暗杠 ×\(an)", an * 2)) }
            return result(items, base << min(ctx.rules.fanCap, items.reduce(0) { $0 + $1.fan }))

        case .changsha:
            let f = flush(ctx)
            var big = 0
            func add(_ n: String) { items.append(FanItem(n, 6)); big += 1 }
            if isAllJiang(ctx) { add("将将胡") }
            if f == .pure { add("清一色") }
            if i.isSevenPairs { add("七小对"); if i.quads > 0 { items[items.count - 1] = FanItem("豪华七小对", 12); big += 1 } }
            else if allTriplets(i) && !(i.blocks.isEmpty) { add("碰碰胡") }
            if ctx.concealed.count == 2 && !ctx.selfDraw && ctx.melds.count == 4 { add("全求人") }
            if ctx.kongReplacement { add("杠上开花") }
            if ctx.afterKongDiscard { add("杠上炮") }
            if ctx.robKong { add("抢杠胡") }
            if ctx.lastTile { add(ctx.selfDraw ? "海底捞月" : "海底炮") }
            if big == 0 {
                guard let p = i.pair, is258(p) else { return nil }
                items.append(FanItem("小胡", ctx.selfDraw ? 2 : 1))
            }
            return result(items, base * items.reduce(0) { $0 + $1.fan })

        case .hangzhou:
            if i.isSevenPairs { items.append(i.quads > 0 ? FanItem("豪华七对", 2) : FanItem("七对子", 1)) }
            if isBaoTou(ctx) {
                items.append(FanItem("爆头", 1))
                if ctx.drift > 0 { items.append(FanItem(ctx.drift > 1 ? "财飘 ×\(ctx.drift)" : "财飘", ctx.drift)) }
            }
            if ctx.kongReplacement { items.append(FanItem("杠开", 1)) }
            if ctx.robKong { items.append(FanItem("抢杠", 1)) }
            if items.isEmpty { items.append(FanItem("平胡", 0)) }
            return result(items, base << items.reduce(0) { $0 + $1.fan })

        case .dongbei:
            let kinds = ctx.allNaturalKinds
            guard i.isSevenPairs || Set(kinds.filter(\.isNumbered).map(\.suit)).count == 3 && kinds.contains(where: \.isTerminalOrHonor)
                  && (i.blocks.contains(where: \.isTripletOrKong) || i.pair?.suit == .dragon)
                  && ctx.melds.contains(where: { !$0.isConcealed }) else { return nil }
            if i.isSevenPairs { items.append(i.quads > 0 ? FanItem("豪华七对", 3) : FanItem("七对", 2)) }
            else if allTriplets(i) { items.append(FanItem("飘胡", 2)) }
            else if i.concealedSets.contains(where: { if case .sequence(let k) = $0 { return TileKind(k.index + 1) == ctx.winningTile }; return false }) { items.append(FanItem("夹胡", 1)) }
            if ctx.selfDraw { items.append(FanItem("自摸", 1)) }
            if ctx.kongReplacement { items.append(FanItem("杠上开花", 1)) }
            if ctx.robKong { items.append(FanItem("抢杠", 1)) }
            if ctx.isDealer { items.append(FanItem("庄家", 1)) }
            if items.isEmpty { items.append(FanItem("平胡", 0)) }
            return result(items, base << min(ctx.rules.fanCap, items.reduce(0) { $0 + $1.fan }))

        case .fuzhou:
            var sets = i.blocks, special = FanItem("", 0)
            func offer(_ n: String, _ v: Int) { if v > special.fan { special = FanItem(n, v) } }
            sets = i.concealedSets
            if ctx.jokers == 3 && ctx.concealed.count > 2 && sets.isEmpty { offer("三金倒", 40) }
            else {
                if ctx.jokers == 3, sets.contains(where: { $0 == .triplet(ctx.wildKind ?? .red) }) { offer("金龙", 120) }
                if ctx.jokers >= 2, i.pair == ctx.wildKind { offer("金雀", 60) }
                if ctx.jokers == 3 { offer("三金倒", 40) }
                if ctx.heavenly { offer("天胡", 30) }
                if kongs.isEmpty && ctx.flowers.isEmpty { offer("无花无杠", 30) } else if kongs.isEmpty && ctx.flowers.count == 1 { offer("一张花", 15) }
            }
            let hu = kongs.reduce(0) { $0 + ($1.isConcealed ? 2 : 1) }
            let streak = ctx.isDealer ? ctx.streak : 0
            let units = 5 + ctx.flowers.count + ctx.jokers + hu + streak
            items.append(FanItem("底", 10))
            if !ctx.flowers.isEmpty { items.append(FanItem("\(ctx.flowers.count) 花", ctx.flowers.count * 2)) }
            if ctx.jokers > 0 { items.append(FanItem("\(ctx.jokers) 金", ctx.jokers * 2)) }
            if hu > 0 { items.append(FanItem("杠", hu * 2)) }
            if streak > 0 { items.append(FanItem("连庄 \(streak)", streak * 2)) }
            if special.fan > 0 { items.append(special) }
            return result(items, base * (units * 2 + special.fan))

        case .guiyang:
            guard Set(ctx.allNaturalKinds.map(\.suit)).count <= 2 else { return nil }
            let pure = flush(ctx) == .pure
            if i.isSevenPairs { items.append(i.quads > 0 ? FanItem("龙七对", 20) : FanItem("小七对", 10)) }
            else if allTriplets(i) { items.append(FanItem("大对子", 5)) }
            if pure { items.append(FanItem("清一色", 10)) }
            if items.isEmpty {
                guard ctx.selfDraw || !kongs.isEmpty || ctx.robKong || ctx.afterKongDiscard else { return nil }     // 通行证
                items.append(FanItem("平胡", 1))
            }
            if ctx.kongReplacement { items.append(FanItem("杠上开花", 1)) }
            if ctx.afterKongDiscard { items.append(FanItem("热炮", 1)) }
            if ctx.robKong { items.append(FanItem("抢杠", 1)) }
            if ctx.selfDraw { items.append(FanItem("自摸", 1)) }
            return result(items, base * items.reduce(0) { $0 + $1.fan })

        case .wuxi:
            var flowers = ctx.flowers.count
            for b in i.concealedSets where b.isTripletOrKong && b.base.isHonor { flowers += !ctx.selfDraw && b.base == ctx.winningTile ? 1 : 2 }      // 别人打的那张凑成的，算碰
            for m in ctx.melds where m.kind != .chi {
                let honor = m.baseKind.isHonor
                if !m.kind.isKong { flowers += honor ? 1 : 0 } else if m.isConcealed { flowers += honor ? 4 : 2 } else { flowers += honor ? 3 : 1 }
            }
            let f = flush(ctx), trips = allTriplets(i)
            var full = 0                                                    // 几个满贯
            if f == .honorsOnly { items.append(FanItem("字一色", 6)); full = 2 }
            else if f == .pure, trips { items.append(FanItem("清碰", 6)); full = 2 }
            else if f == .pure, i.isSevenPairs { items.append(FanItem("清七对", 6)); full = 2 }
            else if f == .pure { items.append(FanItem("清一色", 5)); full = 1 }
            else if i.isSevenPairs { items.append(FanItem("七对", 5)); full = 1 }
            else if f == .mixed, trips { items.append(FanItem("混碰", 5)); full = 1 }
            if full > 0 { items.append(FanItem(full > 1 ? "双满贯" : "满贯", 0)); return result(items, base * 30 * full) }
            guard flowers >= (ctx.selfDraw ? 2 : 3) else { return nil }
            if f == .mixed { items.append(FanItem("混一色", 1)) }
            if trips { items.append(FanItem("碰碰胡", 1)) }
            if ctx.concealed.count == 2 { items.append(FanItem("大吊车", 1)) }
            if ctx.kongReplacement { items.append(FanItem("杠开", 1)) }
            if ctx.selfDraw { items.append(FanItem("自摸", 1)) }
            let raw = flowers << items.reduce(0) { $0 + $1.fan }
            if items.isEmpty { items.append(FanItem("平胡", 0)) }
            items.append(FanItem("\(flowers) 花", 0))
            if raw >= 30 { items.append(FanItem("满贯封顶", 0)) }
            return result(items, base * min(30, raw))
        default: return nil
        }
    }

    /// 杭州爆头：胡之前就已经是“财神做将、其余成牌”，摸什么都胡。
    static func isBaoTou(_ ctx: WinContext) -> Bool {
        var rest = ctx.concealed
        guard let k = rest.firstIndex(of: ctx.winningTile) else { return false }
        rest.remove(at: k)
        let j = rest.filter { $0 == ctx.wildKind }.count
        guard j >= 1 else { return false }
        var c = TileCounts(rest.filter { $0 != ctx.wildKind }).c
        if HandAnalyzer.canFormSets(&c, j - 1) { return true }
        return ctx.melds.isEmpty && rest.count == 13 && c.filter { $0 % 2 == 1 }.count <= j - 1
    }
}

// MARK: - 引擎里各地特有的流程

extension MahjongGame {

    /// 发完牌以后翻的牌：立直的宝牌指示、福州开金、武汉翻赖子。
    func revealIndicators() -> [GameEvent] {
        switch rules.scoring {
        case .riichi:
            return addDora()
        case .fuzhou:
            var out: [GameEvent] = []
            while let t = wall.drawBack()?.tile {
                indicators = [t]
                if rules.isBonus(t.kind) {                       // 翻到花就再翻；也要告诉桌上，不然那张花还扣在牌墙里
                    out.append(.indicatorRevealed(kind: .gold, tile: t, target: t.kind))
                    continue
                }
                wildKind = t.kind
                out.append(.indicatorRevealed(kind: .gold, tile: t, target: t.kind))
                break
            }
            return out
        case .wuhan:
            guard let t = wall.drawBack()?.tile else { return [] }
            var k = t.kind.successor
            if k == .red { k = .green }
            indicators = [t]
            wildKind = k
            return [.indicatorRevealed(kind: .laizi, tile: t, target: k)]
        default: return []
        }
    }

    /// 王牌区第 n 张宝牌指示（牌尾倒数第 3 墩起，往前翻）。
    func doraIndex(_ n: Int) -> Int { ((wall.tiles.count + 1) / 2 - 3 - n) * 2 }
    func addDora() -> [GameEvent] {
        guard indicators.count < 5 else { return [] }
        let t = wall.tiles[doraIndex(indicators.count)]
        indicators.append(t)
        return [.indicatorRevealed(kind: .dora, tile: t, target: Riichi.dora(after: t.kind))]
    }
    func uraIndicators() -> [TileKind] { indicators.indices.map { wall.tiles[doraIndex($0) + 1].kind } }

    // 长沙起手胡
    func openingWins() -> [GameEvent] {
        var out: [GameEvent] = []
        for k in 0..<4 {
            let s = (dealer + k) % 4
            let kinds = players[s].hand.map(\.kind), c = TileCounts(kinds).c
            var names: [String] = []
            if c.contains(4) { names.append("四喜") }
            if !kinds.contains(where: Scorer.is258) { names.append("板板胡") }
            if Set(kinds.map(\.suit)).count < 3 { names.append("缺一色") }
            if c.filter({ $0 >= 3 }).count >= 2 { names.append("六六顺") }
            guard !names.isEmpty else { continue }
            var d = [0, 0, 0, 0]
            for o in 0..<4 where o != s { let v = 2 * rules.baseScore * names.count; d[o] -= v; d[s] += v }
            out.append(.openingWin(seat: s, names: names))
            out += apply(d, reason: "\(players[s].name) \(names.joined(separator: "、"))")
        }
        return out
    }

    // MARK: 报听

    func readyDiscards(seat: Int, from candidates: Set<Int>) -> Set<Int> {
        let p = players[seat]
        if rules.ready == .riichi, p.isOpen || wall.remaining < 4 { return [] }
        var out = Set<Int>()
        for (_, same) in Dictionary(grouping: p.hand.filter { candidates.contains($0.id) }, by: \.kind) {
            var rest = p.hand
            rest.removeAll { $0.id == same[0].id }
            let j = rest.filter { $0.kind == wildKind }.count
            guard HandAnalyzer.shanten(TileCounts(rest.map(\.kind).filter { $0 != wildKind }), jokers: j, meldCount: p.melds.count, rules: rules) <= 0 else { continue }
            if !liveWaits(seat: seat, hand: rest).isEmpty { out.formUnion(same.map(\.id)) }
        }
        return out
    }

    /// 这手牌（少一张）胡哪些：按这种玩法的全部要求算，不是只看牌型。
    public func liveWaits(seat: Int, hand: [Tile]) -> [TileKind] {
        rules.playableKinds.filter { k in
            guard hand.filter({ $0.kind == k }).count < 4 else { return false }
            let fake = Tile(id: -1, kind: k)
            return evaluateWin(seat: seat, tile: fake, concealed: hand + [fake], selfDraw: true, situational: false, assumeReady: true) != nil
        }
    }

    func declareReady(_ tile: Tile, seat: Int) -> [GameEvent] {
        players[seat].ready = true
        var events: [GameEvent] = [.readyDeclared(seat: seat)]
        if rules.ready == .riichi {
            players[seat].doubleReady = players[seat].discardHistory.isEmpty && !claimsHappened
            players[seat].ippatsu = true
            readyTileID = tile.id
            var d = [0, 0, 0, 0]
            d[seat] = -1000
            pot += 1000
            events += apply(d, reason: "\(players[seat].name) 立直")
        }
        if rules.treasure {
            if treasure == nil, let t = wall.drawBack()?.tile { treasure = t.kind }
            if let k = treasure { events.append(.treasureSet(seat: seat, kind: k)) }
        }
        return events + discard(tile, seat: seat)
    }

    func passWin(_ s: Int) {
        players[s].passedWinLock = true
        if rules.scoring == .riichi && players[s].ready { players[s].furitenForever = true }
    }
    func isShapeWin(_ s: Int, _ tile: Tile) -> Bool {
        HandAnalyzer.isWinning(TileCounts(players[s].hand.map(\.kind) + [tile.kind]), jokers: 0, meldCount: players[s].melds.count, rules: rules)
    }
    func shapeWaits(_ s: Int) -> [TileKind] {
        HandAnalyzer.waits(TileCounts(players[s].hand.map(\.kind)), jokers: 0, meldCount: players[s].melds.count, rules: rules, candidates: rules.playableKinds)
    }
    func isTenpai(_ s: Int) -> Bool { !shapeWaits(s).isEmpty }
    public func isFuriten(_ s: Int) -> Bool {
        let h = Set(players[s].discardHistory)
        return players[s].furitenForever || shapeWaits(s).contains(where: h.contains)
    }
    /// 立直后只有不改变听牌的暗杠才行。
    func riichiConcealedKong(seat: Int, drawn: Tile) -> TileKind? {
        let k = drawn.kind, hand = players[seat].hand
        guard hand.filter({ $0.kind == k }).count == 4 else { return nil }
        let before = HandAnalyzer.waits(TileCounts(hand.filter { $0.id != drawn.id }.map(\.kind)), jokers: 0, meldCount: players[seat].melds.count, rules: rules, candidates: rules.playableKinds)
        let after = HandAnalyzer.waits(TileCounts(hand.filter { $0.kind != k }.map(\.kind)), jokers: 0, meldCount: players[seat].melds.count + 1, rules: rules, candidates: rules.playableKinds)
        return before == after ? k : nil
    }

    // MARK: 东北摸宝

    func treasureWin(seat: Int, tile: Tile, concealed: [Tile]) -> WinEvaluation? {
        let rest = concealed.filter { $0.id != tile.id }
        var best: WinEvaluation?, hits = false
        for k in liveWaits(seat: seat, hand: rest) {
            if k == tile.kind { hits = true }
            let fake = Tile(id: -1, kind: k)
            if let e = evaluateWin(seat: seat, tile: fake, concealed: rest + [fake], selfDraw: true, situational: false), best == nil || e.totalFan > best!.totalFan { best = e }
        }
        guard var e = best else { return nil }
        e.items.append(hits ? FanItem("对宝", 3) : FanItem("摸宝", 2))
        e.totalFan += hits ? 3 : 2
        e.cappedFan = min(rules.fanCap, e.totalFan)
        e.pointsPerPayer = rules.baseScore << e.cappedFan
        return e
    }

    // MARK: 付分

    /// 扎鸟落在谁头上：从庄家数起，1、5、9 是庄家。
    func birdSeat(_ t: Tile) -> Int { (dealer + (t.kind.rank - 1) % 4) % 4 }

    /// 新玩法各自的付法；老玩法返回 nil，走通用算法。
    func localPayments(winner w: Int, from: Int?, evaluation e: WinEvaluation, robKong: Bool, birds: [Tile], payers: [Int]) -> [Int]? {
        var d = [0, 0, 0, 0]
        func pay(_ p: Int, _ v: Int) { d[p] -= v; d[w] += v }
        let P = e.pointsPerPayer
        switch rules.scoring {
        case .riichi:
            let b = Riichi.basic(fan: e.totalFan, fu: e.fu), h = dealerStreak
            func up(_ x: Int) -> Int { (x + 99) / 100 * 100 }
            let first = !handWins.contains { $0.fromSeat == from && from != nil }          // 双响时本场和供托只给头一家
            if let f = from { pay(f, up(b * (w == dealer ? 6 : 4)) + (first ? 300 * h : 0)) }
            else { for p in payers { pay(p, up(b * (w == dealer || p == dealer ? 2 : 1)) + 100 * h) } }
            if first, pot > 0 { d[w] += pot; pot = 0 }
        case .shanghai, .fuzhou, .wuxi:
            if let f = from { pay(f, P) } else { for p in payers { pay(p, P) } }
        case .guiyang:
            if let f = from { pay(f, P) } else { for p in payers { pay(p, P) } }
        case .wuhan:                       // 自摸三家都翻倍；点炮三家都付，放炮的翻倍；抢杠一家包
            if robKong, let f = from { pay(f, P * 4) }
            else { for p in payers { pay(p, from == nil || p == from ? P * 2 : P) } }
        case .changsha:
            func share(_ p: Int) -> Int {
                let v = P + (p == dealer || w == dealer ? rules.baseScore : 0)
                return v * (1 + birds.filter { birdSeat($0) == w || birdSeat($0) == p }.count)
            }
            if let f = from { pay(f, share(f)) } else { for p in payers { pay(p, share(p)) } }
        case .hangzhou:
            func share(_ p: Int) -> Int { P * (p == dealer || w == dealer ? 2 << min(2, dealerStreak) : 1) }
            if let f = from { pay(f, payers.reduce(0) { $0 + share($1) }) } else { for p in payers { pay(p, share(p)) } }
        case .dongbei:
            func share(_ p: Int) -> Int {
                var f = e.totalFan
                if p == from { f += 1 }                                  // 点炮的多一番
                if p == dealer { f += 1 }                                // 庄家输也多一番
                if !players[p].isOpen { f += 1 }                         // 没开门的多一番
                return rules.baseScore << min(rules.fanCap, f)
            }
            if let f = from, !players[f].ready { pay(f, payers.reduce(0) { $0 + share($1) }) }      // 没听牌点炮，包三家
            else { for p in payers { pay(p, share(p)) } }
        default: return nil
        }
        return d
    }

    // MARK: 流局与局末

    func riichiDrawPayments() -> [GameEvent] {
        let t = (0..<4).filter(isTenpai)
        guard (1...3).contains(t.count) else { if t.isEmpty { notes.append("四家未听") }; return [] }
        var d = [0, 0, 0, 0]
        for s in 0..<4 { d[s] = t.contains(s) ? 3000 / t.count : -3000 / (4 - t.count) }
        notes.append("听牌：" + t.map { players[$0].name }.joined(separator: "、"))
        return apply(d, reason: "听牌料")
    }

    /// 贵阳：翻鸡、算鸡、算豆、查叫。没叫的人鸡和豆都不算，冲锋鸡还要倒赔。
    func chickenSettlement(exhausted: Bool) -> [GameEvent] {
        var events: [GameEvent] = []
        let yao = TileKind(.tiao, 1)
        var ready: [Int: Int] = [:]
        for s in 0..<4 {
            if let r = handWins.first(where: { $0.seat == s }) { ready[s] = r.evaluation.pointsPerPayer; continue }
            var best = 0
            for k in rules.playableKinds {
                let fake = Tile(id: -1, kind: k)
                if let e = evaluateWin(seat: s, tile: fake, concealed: players[s].hand + [fake], selfDraw: true, situational: false) { best = max(best, e.pointsPerPayer - rules.baseScore) }
            }
            if best > 0 { ready[s] = best }
        }
        if exhausted {                      // 查叫
            var d = [0, 0, 0, 0]
            for s in 0..<4 where ready[s] == nil { for (r, v) in ready { d[s] -= v; d[r] += v } }
            if d.contains(where: { $0 != 0 }) { notes.append("查叫"); events += apply(d, reason: "查叫") }
            return events
        }
        guard !handWins.isEmpty else { return events }
        var golden = false, flipped: TileKind?
        if let t = wall.revealForHorses(1).first {
            let k = t.kind.successor
            golden = k == yao
            flipped = golden ? nil : k
            events.append(.indicatorRevealed(kind: .chicken, tile: t, target: k))
            notes.append(golden ? "金鸡" : "翻牌鸡：\(k.name)")
        }
        var d = [0, 0, 0, 0]
        func collect(_ s: Int, _ v: Int) { for o in 0..<4 where o != s { d[o] -= v * rules.baseScore; d[s] += v * rules.baseScore } }
        let unit = golden ? 2 : 1
        for s in 0..<4 {
            guard ready[s] != nil else {
                if let f = firstChicken, f.seat == s, f.claimedBy == nil {              // 没叫的冲锋鸡倒赔
                    for r in ready.keys { d[s] -= 2 * unit * rules.baseScore; d[r] += 2 * unit * rules.baseScore }
                }
                continue
            }
            var all = players[s].hand.map(\.kind) + players[s].melds.flatMap { $0.tiles.map(\.kind) } + players[s].discards.map(\.kind)
            if let r = handWins.first(where: { $0.seat == s && $0.fromSeat != nil }) { all.append(r.tile.kind) }
            var v = all.filter { $0 == yao }.count * unit
            if let f = flipped { v += all.filter { $0 == f }.count }
            if let f = firstChicken, f.seat == s, f.claimedBy == nil { v += unit }      // 冲锋鸡多算一份
            if v > 0 { collect(s, v) }
            for m in players[s].melds {                                                 // 豆
                switch m.kind {
                case .kong(.exposed): if let f = m.fromSeat { d[f] -= 3 * rules.baseScore; d[s] += 3 * rules.baseScore }
                case .kong: collect(s, 3)
                default: break
                }
            }
        }
        if let f = firstChicken, let c = f.claimedBy, ready[c] != nil { d[f.seat] -= unit * rules.baseScore; d[c] += unit * rules.baseScore; notes.append("责任鸡") }
        events += apply(d, reason: "鸡和豆")
        return events
    }
}
