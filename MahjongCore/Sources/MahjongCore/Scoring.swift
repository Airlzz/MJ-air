import Foundation

/// 一项番型。
public struct FanItem: Hashable, Sendable, Codable, Identifiable {
    public var name: String
    public var fan: Int
    public var id: String { name }

    public init(_ name: String, _ fan: Int) {
        self.name = name
        self.fan = fan
    }
}

/// 胡牌时的完整上下文。
public struct WinContext: Sendable {
    public var rules: RuleSet
    /// 暗手（含胡的那张）。
    public var concealed: [TileKind]
    public var melds: [Meld]
    public var winningTile: TileKind
    public var selfDraw: Bool
    public var kongReplacement: Bool = false   // 杠上开花
    public var afterKongDiscard: Bool = false  // 杠上炮
    public var robKong: Bool = false           // 抢杠胡
    public var lastTile: Bool = false          // 海底捞月 / 河底炮
    public var heavenly: Bool = false          // 天胡
    public var earthly: Bool = false           // 地胡
    public var seatWind: TileKind = .east
    public var roundWind: TileKind = .east
    public var flowers: [TileKind] = []
    public var wildKind: TileKind?
    public var missingSuit: Suit?
    public var lastOfKind = false              // 和绝张：这种牌场上已经亮出三张
    public var isDealer = false
    public var ready = false
    public var doubleReady = false
    public var ippatsu = false
    public var dora: [TileKind] = []           // 指示牌
    public var ura: [TileKind] = []
    public var streak = 0                      // 连庄
    public var loneKongs: [TileKind] = []
    public var drift = 0                       // 财飘次数
    public var treasure = 0                    // 东北：1 = 摸宝，2 = 对宝

    public init(rules: RuleSet, concealed: [TileKind], melds: [Meld], winningTile: TileKind, selfDraw: Bool) {
        self.rules = rules
        self.concealed = concealed
        self.melds = melds
        self.winningTile = winningTile
        self.selfDraw = selfDraw
    }

    var jokers: Int { wildKind.map { w in concealed.filter { $0 == w }.count } ?? 0 }
    var naturalCounts: TileCounts { TileCounts(concealed.filter { $0 != wildKind }) }
    /// 所有牌（暗手 + 副露），癞子不计花色。
    var allNaturalKinds: [TileKind] { concealed.filter { $0 != wildKind } + melds.flatMap { $0.tiles.map(\.kind) } }
    var isMenQian: Bool { melds.allSatisfy { $0.isConcealed } }
}

/// 计分结果。
public struct WinEvaluation: Sendable, Hashable, Codable {
    public var items: [FanItem]
    public var totalFan: Int
    /// 封顶后的番数。
    public var cappedFan: Int
    /// 每个付款人应付的分数（不含买马/抓码倍数）。
    public var pointsPerPayer: Int
    public var shape: WinShape
    /// 日麻的符。
    public var fu: Int = 0

    public var title: String {
        items.max(by: { $0.fan < $1.fan })?.name ?? "胡"
    }
}

public enum Scorer {

    /// 胡牌是否成立、值多少。不成立（不是胡牌型、不够起胡番、未打完缺门）返回 nil。
    public static func evaluate(_ ctx: WinContext) -> WinEvaluation? {
        if let m = ctx.missingSuit, ctx.allNaturalKinds.contains(where: { $0.suit == m }) { return nil }

        let counts = ctx.naturalCounts
        let jokers = ctx.jokers
        var shapes = HandAnalyzer.winShapes(counts, jokers: jokers, meldCount: ctx.melds.count,
                                            rules: ctx.rules, wildKind: ctx.wildKind)
        // 红中麻将：四个红中直接胡
        if ctx.rules.scoring == .hongzhong, jokers == 4, shapes.isEmpty {
            shapes.append(.standard(Decomposition(pair: ctx.wildKind ?? .red, sets: [])))
        }
        if ctx.rules.scoring == .fuzhou, jokers == 3, shapes.isEmpty, ctx.selfDraw {   // 三金倒：三张金不管牌型直接胡
            shapes.append(.standard(Decomposition(pair: ctx.wildKind ?? .red, sets: [])))
        }
        if ctx.rules.scoring == .changsha, shapes.isEmpty, isAllJiang(ctx) {            // 将将胡：全是二五八，不用成牌
            shapes.append(.standard(Decomposition(pair: ctx.winningTile, sets: [])))
        }
        guard !shapes.isEmpty else { return nil }
        if ctx.rules.scoring == .riichi { return Riichi.evaluate(ctx, shapes) }

        var best: WinEvaluation?
        for shape in shapes {
            let items: [FanItem]
            switch ctx.rules.scoring {
            case .sichuan: items = sichuan(ctx, shape)
            case .hongzhong: items = hongzhong(ctx, shape)
            case .guangdongTuidao: items = guangdong(ctx, shape)
            case .cantonese: items = cantonese(ctx, shape)
            case .guobiao: items = guobiao(ctx, shape)
            case .taiwan: items = taiwan(ctx, shape)
            default:
                guard let ev = local(ctx, shape) else { continue }
                if best == nil || ev.pointsPerPayer > best!.pointsPerPayer { best = ev }
                continue
            }
            let total = items.reduce(0) { $0 + $1.fan }
            let cap = ctx.rules.fanCap
            let capped = cap > 0 ? min(total, cap) : total
            let points = pointsFor(ctx, cappedFan: capped)
            let ev = WinEvaluation(items: items, totalFan: total, cappedFan: capped, pointsPerPayer: points, shape: shape)
            if best == nil || ev.pointsPerPayer > best!.pointsPerPayer
                || (ev.pointsPerPayer == best!.pointsPerPayer && ev.totalFan > best!.totalFan) {
                best = ev
            }
        }
        guard let result = best else { return nil }
        // 国标花牌不算起和番
        let qualifying = result.items.filter { !$0.name.hasPrefix("花牌") }.reduce(0) { $0 + $1.fan }
        if qualifying < ctx.rules.minFan { return nil }
        return result
    }

    static func pointsFor(_ ctx: WinContext, cappedFan: Int) -> Int {
        let base = ctx.rules.baseScore
        switch ctx.rules.scoring {
        case .sichuan:
            var p = base << cappedFan
            if ctx.selfDraw && !ctx.rules.selfDrawBonusFan { p += base } // 自摸加底
            return p
        case .hongzhong, .guangdongTuidao, .cantonese:
            return base << cappedFan
        case .guobiao:
            return cappedFan * base
        case .taiwan:
            return base * (3 + cappedFan)   // 底 + 台
        default:
            return base * max(1, cappedFan)
        }
    }

    // MARK: - 公共判断

    struct ShapeInfo {
        var blocks: [Block]       // 全部面子（暗手拆出来的 + 副露）
        var pair: TileKind?
        var concealedSets: [Block]
        var isSevenPairs = false
        var quads = 0
        var isOrphans = false
    }

    static func info(_ ctx: WinContext, _ shape: WinShape) -> ShapeInfo {
        switch shape {
        case .standard(let d):
            return ShapeInfo(blocks: d.sets + ctx.melds.map(\.asBlock), pair: d.pair, concealedSets: d.sets)
        case .sevenPairs(let q):
            return ShapeInfo(blocks: [], pair: nil, concealedSets: [], isSevenPairs: true, quads: q)
        case .thirteenOrphans:
            return ShapeInfo(blocks: [], pair: nil, concealedSets: [], isOrphans: true)
        case .knitted, .knittedStraight:
            return ShapeInfo(blocks: [], pair: nil, concealedSets: [], isOrphans: true)
        }
    }

    /// 花色情况：清一色 / 混一色 / 字一色。
    enum Flush { case pure, mixed, honorsOnly, none }

    static func flush(_ ctx: WinContext) -> Flush {
        let kinds = ctx.allNaturalKinds
        let suits = Set(kinds.filter(\.isNumbered).map(\.suit))
        let hasHonor = kinds.contains(where: \.isHonor)
        if suits.isEmpty { return hasHonor ? .honorsOnly : .none }
        if suits.count == 1 { return hasHonor ? .mixed : .pure }
        return .none
    }

    static func allTriplets(_ i: ShapeInfo) -> Bool {
        !i.isSevenPairs && !i.isOrphans && i.blocks.allSatisfy(\.isTripletOrKong)
    }

    static func allSequences(_ i: ShapeInfo) -> Bool {
        !i.isSevenPairs && !i.isOrphans && !i.blocks.isEmpty && i.blocks.allSatisfy(\.isSequence)
    }

    /// 四张一样的“根”数（四川）。
    static func roots(_ ctx: WinContext) -> Int {
        // 只数天然的四张（暗手四张、杠、碰了又摸到第四张都算）
        TileCounts(ctx.allNaturalKinds).c.filter { $0 == 4 }.count
    }

    static func tripletCount(_ i: ShapeInfo, of kind: TileKind) -> Bool {
        i.blocks.contains { $0.isTripletOrKong && $0.base == kind }
    }

    // MARK: - 四川血战到底

    static func sichuan(_ ctx: WinContext, _ shape: WinShape) -> [FanItem] {
        let i = info(ctx, shape)
        var items: [FanItem] = []
        let f = flush(ctx)
        var rootCount = roots(ctx)

        if ctx.heavenly { return [FanItem("天胡", max(ctx.rules.fanCap, 5))] }
        if ctx.earthly { return [FanItem("地胡", max(ctx.rules.fanCap, 5))] }

        if i.isSevenPairs {
            if i.quads > 0 {
                items.append(FanItem(f == .pure ? "清龙七对" : "龙七对", f == .pure ? 5 : 3))
                rootCount = max(0, rootCount - 1)
            } else {
                items.append(FanItem(f == .pure ? "清七对" : "七对", f == .pure ? 4 : 2))
            }
        } else {
            let pengpeng = allTriplets(i)
            let allKinds = i.blocks.flatMap(\.kinds) + (i.pair.map { [$0, $0] } ?? [])
            let jiang = pengpeng && allKinds.allSatisfy { $0.isNumbered && [2, 5, 8].contains($0.rank) }
            let yaojiu = !i.blocks.isEmpty && i.blocks.allSatisfy { b in b.kinds.contains(where: \.isTerminal) }
                && (i.pair.map(\.isTerminal) ?? false)
            let jingou = ctx.concealed.count == 2 && ctx.melds.count == 4

            if f == .pure && pengpeng {
                items.append(FanItem("清对", 3))
            } else if jiang {
                items.append(FanItem("将对", 3))
            } else {
                if f == .pure { items.append(FanItem("清一色", 2)) }
                if pengpeng { items.append(FanItem("对对胡", 1)) }
            }
            if yaojiu { items.append(FanItem("带幺九", 2)) }
            if jingou { items.append(FanItem("金钩钓", 1)) }
        }
        if rootCount > 0 { items.append(FanItem(rootCount > 1 ? "根 ×\(rootCount)" : "根", rootCount)) }
        if ctx.kongReplacement { items.append(FanItem("杠上开花", 1)) }
        if ctx.afterKongDiscard { items.append(FanItem("杠上炮", 1)) }
        if ctx.robKong { items.append(FanItem("抢杠胡", 1)) }
        if ctx.lastTile { items.append(FanItem(ctx.selfDraw ? "海底捞月" : "海底炮", 1)) }
        if ctx.selfDraw && ctx.rules.selfDrawBonusFan { items.append(FanItem("自摸", 1)) }
        if items.isEmpty { items.append(FanItem("平胡", 0)) }
        return items
    }

    // MARK: - 红中麻将

    static func hongzhong(_ ctx: WinContext, _ shape: WinShape) -> [FanItem] {
        let i = info(ctx, shape)
        var items: [FanItem] = []
        if ctx.jokers == 4 { items.append(FanItem("四红中", 2)) }
        if i.isSevenPairs {
            items.append(i.quads > 0 ? FanItem("豪华七对", 2) : FanItem("七对", 1))
        } else if allTriplets(i) && !i.blocks.isEmpty {
            items.append(FanItem("碰碰胡", 1))
        }
        if flush(ctx) == .pure { items.append(FanItem("清一色", 1)) }
        if ctx.jokers == 0, ctx.rules.horseCount == 0 || ctx.rules.horseAllHit { items.append(FanItem("无红中", 1)) }      // 按档抓马时，没红中的好处是多抓两张
        if ctx.kongReplacement { items.append(FanItem("杠上开花", 1)) }
        if ctx.robKong { items.append(FanItem("抢杠胡", 0)) }
        if items.isEmpty || items.allSatisfy({ $0.fan == 0 }) { items.insert(FanItem("平胡", 0), at: 0) }
        return items
    }

    // MARK: - 广东推倒胡（含 100 张）

    static func guangdong(_ ctx: WinContext, _ shape: WinShape) -> [FanItem] {
        let i = info(ctx, shape)
        var items: [FanItem] = []
        let f = flush(ctx)
        if ctx.heavenly { items.append(FanItem("天胡", 3)) }
        if ctx.earthly { items.append(FanItem("地胡", 2)) }
        if i.isOrphans {
            items.append(FanItem("十三幺", 3))
        } else if i.isSevenPairs {
            switch i.quads {
            case 0: items.append(FanItem("七小对", 1))
            case 1: items.append(FanItem("豪华七小对", 2))
            default: items.append(FanItem("双豪华七小对", 3))
            }
        } else {
            let dragonsP = [TileKind.red, .green, .white].filter { tripletCount(i, of: $0) }.count
            let windsP = [TileKind.east, .south, .west, .north].filter { tripletCount(i, of: $0) }.count
            if dragonsP == 3 { items.append(FanItem("大三元", 3)) }
            else if dragonsP == 2, let p = i.pair, p.suit == .dragon { items.append(FanItem("小三元", 2)) }
            if windsP == 4 { items.append(FanItem("大四喜", 3)) }
            else if windsP == 3, let p = i.pair, p.suit == .wind { items.append(FanItem("小四喜", 2)) }
            if allTriplets(i) {
                let allTH = i.blocks.allSatisfy { $0.base.isTerminalOrHonor } && (i.pair?.isTerminalOrHonor ?? false)
                if allTH && f != .honorsOnly {
                    let hasHonor = ctx.allNaturalKinds.contains(where: \.isHonor)
                    items.append(FanItem(hasHonor ? "混幺九" : "清幺九", hasHonor ? 2 : 3))
                } else {
                    items.append(FanItem("碰碰胡", 1))
                }
            }
        }
        switch f {
        case .pure: items.append(FanItem("清一色", 2))
        case .mixed: items.append(FanItem("混一色", 1))
        case .honorsOnly: items.append(FanItem("字一色", 3))
        case .none: break
        }
        if ctx.kongReplacement { items.append(FanItem("杠上开花", 1)) }
        if ctx.robKong { items.append(FanItem("抢杠胡", 1)) }
        if ctx.lastTile && ctx.selfDraw { items.append(FanItem("海底捞月", 1)) }
        if items.isEmpty { items.append(FanItem("鸡胡", 0)) }
        return items
    }

    // MARK: - 广东鸡平胡 / 港式台番

    static func cantonese(_ ctx: WinContext, _ shape: WinShape) -> [FanItem] {
        let i = info(ctx, shape)
        let cap = max(ctx.rules.fanCap, 10)
        var items: [FanItem] = []
        let f = flush(ctx)

        // 满贯牌型
        if ctx.heavenly { return [FanItem("天糊", cap)] }
        if ctx.earthly { return [FanItem("地糊", cap)] }
        if i.isOrphans { return [FanItem("十三么", cap)] }
        if f == .honorsOnly && !i.isSevenPairs { return [FanItem("字一色", cap)] }
        if ctx.melds.filter({ $0.kind.isKong }).count == 4 { return [FanItem("十八罗汉", cap)] }
        if isNineGates(ctx) { return [FanItem("九子连环", cap)] }

        // 花
        if ctx.rules.flowersAsBonus {
            if ctx.flowers.isEmpty {
                items.append(FanItem("无花", 1))
            } else {
                let seatIdx = ctx.seatWind.rank // 1..4
                let own = ctx.flowers.filter { ($0.rank - 1) % 4 + 1 == seatIdx }.count
                if own > 0 { items.append(FanItem(own > 1 ? "正花 ×\(own)" : "正花", own)) }
                let seasons = ctx.flowers.filter { $0.rank <= 4 }.count
                let plants = ctx.flowers.filter { $0.rank > 4 }.count
                if seasons == 4 { items.append(FanItem("一台花（春夏秋冬）", 2)) }
                if plants == 4 { items.append(FanItem("一台花（梅兰竹菊）", 2)) }
            }
        }

        if i.isSevenPairs {
            items.append(FanItem("七对", 4))
        } else {
            let dragonsP = [TileKind.red, .green, .white].filter { tripletCount(i, of: $0) }.count
            let windsP = [TileKind.east, .south, .west, .north].filter { tripletCount(i, of: $0) }.count
            if dragonsP == 3 {
                items.append(FanItem("大三元", 8))
            } else if dragonsP == 2, let p = i.pair, p.suit == .dragon {
                items.append(FanItem("小三元", 5))
            } else if dragonsP > 0 {
                items.append(FanItem(dragonsP > 1 ? "三元牌 ×\(dragonsP)" : "三元牌", dragonsP))
            }
            if windsP == 4 {
                return [FanItem("大四喜", cap)]
            } else if windsP == 3, let p = i.pair, p.suit == .wind {
                items.append(FanItem("小四喜", min(cap, 10)))
            } else {
                if tripletCount(i, of: ctx.seatWind) { items.append(FanItem("门风", 1)) }
                if tripletCount(i, of: ctx.roundWind) { items.append(FanItem("圈风", 1)) }
            }
            if allTriplets(i) {
                let allTH = i.blocks.allSatisfy { $0.base.isTerminalOrHonor } && (i.pair?.isTerminalOrHonor ?? false)
                let hasHonor = ctx.allNaturalKinds.contains(where: \.isHonor)
                if allTH && !hasHonor { return [FanItem("清么九", cap)] }
                let concealedTriplets = i.concealedSets.filter(\.isTripletOrKong).count
                    + ctx.melds.filter(\.isConcealed).count
                if concealedTriplets == 4 && ctx.selfDraw {
                    items.append(FanItem("坎坎糊", 8))
                } else {
                    items.append(FanItem("对对糊", 3))
                }
                if allTH { items.append(FanItem("混么九", 4)) }
            }
            if allSequences(i) { items.append(FanItem("平糊", 1)) }
        }
        switch f {
        case .pure: items.append(FanItem("清一色", 7))
        case .mixed: items.append(FanItem("混一色", 3))
        default: break
        }
        if ctx.isMenQian { items.append(FanItem("门前清", 1)) }
        if ctx.selfDraw { items.append(FanItem("自摸", 1)) }
        if ctx.kongReplacement { items.append(FanItem("杠上开花", 2)) }
        if ctx.robKong { items.append(FanItem("抢杠", 1)) }
        if ctx.lastTile && ctx.selfDraw { items.append(FanItem("海底捞月", 1)) }
        let total = items.reduce(0) { $0 + $1.fan }
        if total == 0 { items.append(FanItem("鸡糊", 0)) }
        return items
    }

    static func isNineGates(_ ctx: WinContext) -> Bool {
        guard ctx.melds.isEmpty, ctx.jokers == 0 else { return false }
        let kinds = ctx.concealed
        guard let suit = kinds.first?.suit, suit.isNumbered, kinds.allSatisfy({ $0.suit == suit }) else { return false }
        var c = Array(repeating: 0, count: 10)
        for k in kinds { c[k.rank] += 1 }
        return c[1] >= 3 && c[9] >= 3 && (2...8).allSatisfy { c[$0] >= 1 }
    }
}
