import Foundation

/// 用哪些牌组成一副牌。
public struct TileSetSpec: Codable, Sendable, Hashable {
    public var wan: Bool
    public var tiao: Bool
    public var tong: Bool
    public var winds: Bool
    public var dragons: Bool
    /// 只加四张红中（红中麻将 108+4=112 张）。dragons 为 true 时忽略。
    public var redDragonsOnly: Bool
    public var flowers: Bool

    public init(wan: Bool = true, tiao: Bool = true, tong: Bool = true, winds: Bool = true,
                dragons: Bool = true, redDragonsOnly: Bool = false, flowers: Bool = false) {
        self.wan = wan; self.tiao = tiao; self.tong = tong; self.winds = winds
        self.dragons = dragons; self.redDragonsOnly = redDragonsOnly; self.flowers = flowers
    }

    public var kinds: [TileKind] {
        var ks: [TileKind] = []
        if wan { ks += (1...9).map { TileKind(.wan, $0) } }
        if tiao { ks += (1...9).map { TileKind(.tiao, $0) } }
        if tong { ks += (1...9).map { TileKind(.tong, $0) } }
        if winds { ks += (1...4).map { TileKind(.wind, $0) } }
        if dragons { ks += (1...3).map { TileKind(.dragon, $0) } }
        else if redDragonsOnly { ks.append(.red) }
        return ks
    }

    public var flowerKinds: [TileKind] { flowers ? (1...8).map { TileKind(.flower, $0) } : [] }

    public var tileCount: Int { kinds.count * 4 + flowerKinds.count }

    /// 生成整副实体牌（id 从 0 连续编号）。
    public func makeTiles() -> [Tile] {
        var tiles: [Tile] = []
        var id = 0
        for k in kinds {
            for _ in 0..<4 { tiles.append(Tile(id: id, kind: k)); id += 1 }
        }
        for f in flowerKinds { tiles.append(Tile(id: id, kind: f)); id += 1 }
        return tiles
    }

    public var suitsPresent: [Suit] {
        var s: [Suit] = []
        if wan { s.append(.wan) }
        if tiao { s.append(.tiao) }
        if tong { s.append(.tong) }
        return s
    }
}

/// 癞子 / 鬼牌规则。
public enum WildcardRule: Codable, Sendable, Hashable {
    case none
    /// 固定某种牌当万能牌（例如红中麻将的红中）。
    case fixed(TileKind)
    /// 开局翻一张，下一张为鬼（翻鬼）。
    case flipped
}

/// 计分体系。不同地方的番型表完全不同，各自实现。
public enum ScoringSystem: String, Codable, Sendable, Hashable {
    case sichuan          // 四川血战到底
    case hongzhong        // 红中麻将（癞子）
    case guangdongTuidao  // 广东推倒胡（含 100 张）
    case cantonese        // 广东鸡平胡 / 港式台番
    case guobiao          // 国标麻将 81 番
    case taiwan           // 台湾十六张
    case riichi           // 日本立直
    case shanghai         // 上海敲麻
    case wuhan            // 武汉红中赖子杠
    case changsha         // 长沙麻将
    case hangzhou         // 杭州麻将
    case dongbei          // 东北（哈尔滨）麻将
    case fuzhou           // 福州麻将
    case guiyang          // 贵阳捉鸡
    case wuxi             // 无锡麻将
}

public enum VariantID: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case sichuanBloodBattle
    case hongzhong112
    case guangdongTuidao136
    case guangdong100
    case cantoneseJiPing
    case hongKongOldStyle
    case guobiao
    case taiwan16
    case riichi
    case shanghai
    case wuhan
    case changsha
    case hangzhou
    case dongbei
    case fuzhou
    case guiyang
    case wuxi

    public var id: String { rawValue }
}

/// 听牌要不要声明。
public enum ReadyRule: String, Codable, Sendable, Hashable {
    case none
    /// 必须先报听（敲牌）才能胡；报了就不能换牌。
    case required
    /// 日本立直：门清听牌可以押一根棒子，不立直也能胡。
    case riichi
}

/// 一套完整规则。所有玩法差异都集中在这里，引擎和 AI 只看这个结构。
public struct RuleSet: Codable, Sendable, Hashable {
    public var variant: VariantID
    public var name: String
    public var region: String
    public var summary: String
    public var tileSet: TileSetSpec
    public var scoring: ScoringSystem

    public var handSize: Int = 13

    // 吃碰杠
    public var allowChi: Bool = false
    public var allowPong: Bool = true
    public var allowKong: Bool = true

    // 胡牌方式
    public var allowDiscardWin: Bool = true      // 能否点炮胡
    public var allowRobKong: Bool = true         // 抢杠胡
    public var multipleWinners: Bool = true      // 一炮多响（否则截胡：按出牌顺序最近者胡）
    public var sevenPairs: Bool = true           // 七对
    public var sevenPairsAllowsFourOfKind: Bool = true // 四张一样可算两对（龙七对/豪华七对）
    public var thirteenOrphans: Bool = false     // 十三幺
    public var guobiaoSpecials: Bool = false     // 国标：全不靠、七星不靠、组合龙

    // 特殊流程
    public var wildcard: WildcardRule = .none
    public var wildcardCanBeClaimed: Bool = false
    public var requireMissingSuit: Bool = false  // 定缺
    public var exchangeThree: Bool = false       // 换三张
    public var bloodBattle: Bool = false         // 血战到底：一家胡后其余继续
    public var flowersAsBonus: Bool = false      // 花牌补花

    public var ready: ReadyRule = .none
    public var dragonsAsFlowers: Bool = false    // 中发白当花（上海、福州）
    public var windsAsFlowers: Bool = false      // 东南西北当花（福州）
    public var openGold: Bool = false            // 补完花再翻一张定金牌（福州）
    /// 摸到就能单张开杠的牌（武汉的红中）；赖子也可以这样杠掉。
    public var loneKongKinds: [TileKind] = []
    public var treasure: Bool = false            // 宝牌：第一家报听后定宝（东北）
    public var openingWins: Bool = false         // 起手胡（长沙）

    // 计分参数
    public var minFan: Int = 0                   // 起胡番
    public var fanCap: Int = 0                   // 封顶番，0 = 不封顶
    public var baseScore: Int = 1                // 一份是几分。固定 1，不给人改
    public var selfDrawBonusFan: Bool = true     // 自摸加番（否则加底）
    public var horseCount: Int = 0               // 抓马张数，0 = 不抓
    public var horseAllHit: Bool = false         // 爆炸马：只抓一张，抓到几点就算中几马
    /// 连庄加码：nil / 0 不加，1 加分，2 加马。可选，老客户端发来的规则里没有。
    public var streakBonus: Int?
    public var deadWallSize: Int = 0             // 留牌（不可摸）

    public var startingScore: Int = 0            // 从 0 记起，赢了是正、输了是负

    // 场次设置。可选，老版本的客户端发来的规则里没有也能读。
    public var rounds: Int?
    public var turnSeconds: Int?

    public init(variant: VariantID, name: String, region: String, summary: String,
                tileSet: TileSetSpec, scoring: ScoringSystem) {
        self.variant = variant
        self.name = name
        self.region = region
        self.summary = summary
        self.tileSet = tileSet
        self.scoring = scoring
    }

    public var fixedWildcard: TileKind? {
        if case .fixed(let k) = wildcard { return k }
        return nil
    }

    /// 这种玩法能不能抓马（四川血战、国标、台湾没有这个规矩）。
    public var supportsHorses: Bool {
        switch scoring {
        case .hongzhong, .guangdongTuidao, .cantonese, .changsha: return true
        default: return false
        }
    }

    /// 摸到要亮出来补张的牌。
    public func isBonus(_ k: TileKind) -> Bool {
        guard flowersAsBonus else { return false }
        return k.isFlower || (dragonsAsFlowers && k.suit == .dragon) || (windsAsFlowers && k.suit == .wind)
    }
    /// 真正拿来组牌的种类。
    public var playableKinds: [TileKind] { tileSet.kinds.filter { !isBonus($0) && !loneKongKinds.contains($0) } }

    /// 抓马设置的文字说明。
    public var horseText: String {
        horseAllHit ? "爆炸马" : horseCount == 0 ? "不抓" : scoring == .hongzhong ? "\(horseCount)-\(horseCount + 2) 马" : "\(horseCount) 马"
    }
    /// 这一把抓几张马。红中麻将：有红中抓少的那档，没红中多抓两张；庄家连庄加马，每连一庄多两张。
    public func horsesToDraw(hasWild: Bool, dealerStreak: Int) -> Int {
        if horseAllHit { return 1 }
        guard horseCount > 0 else { return 0 }
        return horseCount + (scoring == .hongzhong && !hasWild ? 2 : 0) + (streakMode == 2 ? min(10, dealerStreak * 2) : 0)
    }
    /// 连庄加码只有红中和广东麻将有。
    public var canBonusStreak: Bool { supportsHorses && scoring != .changsha }
    public var streakMode: Int { canBonusStreak ? streakBonus ?? 0 : 0 }

    /// 血战：胡了只亮胡的那一张，手牌扣到局末，别人还在打。
    public var quietWins: Bool { bloodBattle }
    /// 暗杠翻开最上面一张，让人知道杠的是什么。
    public var showsConcealedKong: Bool { scoring == .sichuan }
    /// 局末把牌亮出来给大家看的座位（胡的人自己总是亮的）。
    public func seatsToShow(draw: Bool, tenpai: Set<Int>) -> Set<Int> {
        switch scoring {
        case .hongzhong, .guangdongTuidao, .cantonese: return [0, 1, 2, 3]          // 一起倒牌
        case .sichuan, .guiyang: return draw ? [0, 1, 2, 3] : []                    // 流局要验牌
        case .riichi: return draw ? tenpai : []
        default: return []
        }
    }

    /// 某一局实际的癞子（翻鬼时由开局翻牌决定）。
    public func effectiveWildcard(flipped: TileKind?) -> TileKind? {
        switch wildcard {
        case .none: return nil
        case .fixed(let k): return k
        case .flipped: return flipped?.successor
        }
    }
}

public extension RuleSet {
    static func preset(_ id: VariantID) -> RuleSet {
        switch id {
        case .sichuanBloodBattle: return .sichuan
        case .hongzhong112: return .hongzhong
        case .guangdongTuidao136: return .guangdongTuidao
        case .guangdong100: return .guangdong100
        case .cantoneseJiPing: return .cantoneseJiPing
        case .hongKongOldStyle: return .hongKong
        case .guobiao: return .guobiao
        case .taiwan16: return .taiwan
        case .riichi: return .riichi
        case .shanghai: return .shanghai
        case .wuhan: return .wuhan
        case .changsha: return .changsha
        case .hangzhou: return .hangzhou
        case .dongbei: return .dongbei
        case .fuzhou: return .fuzhou
        case .guiyang: return .guiyang
        case .wuxi: return .wuxi
        }
    }

    static var allPresets: [RuleSet] { VariantID.allCases.map(preset) }

    /// 四川麻将 · 血战到底：108 张，只碰杠不吃，定缺，换三张，一家胡了其余继续。
    static var sichuan: RuleSet {
        var r = RuleSet(variant: .sichuanBloodBattle, name: "四川血战到底", region: "四川",
                        summary: "108 张 · 换三张 · 定缺 · 不能吃 · 一家胡后血战到底",
                        tileSet: TileSetSpec(winds: false, dragons: false), scoring: .sichuan)
        r.allowChi = false
        r.requireMissingSuit = true
        r.exchangeThree = true
        r.bloodBattle = true
        r.sevenPairs = true
        r.fanCap = 4
        r.selfDrawBonusFan = false   // 自摸加底
        r.multipleWinners = true
        return r
    }

    /// 红中麻将：108 + 4 红中 = 112 张，红中是万能癞子，只碰杠不吃，默认只能自摸，抓码。
    static var hongzhong: RuleSet {
        var r = RuleSet(variant: .hongzhong112, name: "红中麻将", region: "湖南 · 湖北 · 广东",
                        summary: "112 张 · 红中癞子 · 只能自摸 · 可抢杠 · 抓马",
                        tileSet: TileSetSpec(winds: false, dragons: false, redDragonsOnly: true),
                        scoring: .hongzhong)
        r.wildcard = .fixed(.red)
        r.allowChi = false
        r.allowDiscardWin = false
        r.allowRobKong = true
        r.sevenPairs = true
        r.horseCount = 4
        return r
    }

    /// 广东推倒胡（136 张）：不吃，碰杠，鸡胡可胡，可点炮，买马。
    static var guangdongTuidao: RuleSet {
        var r = RuleSet(variant: .guangdongTuidao136, name: "广东推倒胡", region: "广东",
                        summary: "136 张 · 不能吃 · 鸡胡可胡 · 可抢杠 · 抓马",
                        tileSet: TileSetSpec(), scoring: .guangdongTuidao)
        r.allowChi = false
        r.thirteenOrphans = true
        r.horseCount = 4
        r.multipleWinners = false
        return r
    }

    /// 广东 100 张：去掉万子（条 + 筒 + 字牌 = 100 张），推倒胡规则。
    static var guangdong100: RuleSet {
        var r = RuleSet(variant: .guangdong100, name: "广东一百张", region: "广东",
                        summary: "100 张（无万子）· 不能吃 · 推倒胡 · 抓马",
                        tileSet: TileSetSpec(wan: false), scoring: .guangdongTuidao)
        r.allowChi = false
        r.thirteenOrphans = false // 没有万子，十三幺不成立
        r.horseCount = 4
        r.multipleWinners = false
        return r
    }

    /// 广东鸡平胡：144 张带花，可吃碰杠，鸡胡平胡可胡，按港式番数计分。
    static var cantoneseJiPing: RuleSet {
        var r = RuleSet(variant: .cantoneseJiPing, name: "广东鸡平胡", region: "广东 · 香港",
                        summary: "144 张带花 · 可吃碰杠 · 鸡胡可胡 · 港式番数",
                        tileSet: TileSetSpec(flowers: true), scoring: .cantonese)
        r.allowChi = true
        r.flowersAsBonus = true
        r.thirteenOrphans = true
        r.sevenPairs = true
        r.sevenPairsAllowsFourOfKind = false
        r.minFan = 0
        r.fanCap = 13
        r.multipleWinners = false
        return r
    }

    /// 国标麻将（中国麻将竞赛规则）：144 张，81 番，8 番起和，花牌不计起和番。
    static var guobiao: RuleSet {
        var r = RuleSet(variant: .guobiao, name: "国标麻将", region: "全国 · 竞赛",
                        summary: "144 张 · 81 番 · 8 番起和 · 可吃碰杠 · 全不靠组合龙",
                        tileSet: TileSetSpec(flowers: true), scoring: .guobiao)
        r.allowChi = true
        r.flowersAsBonus = true
        r.sevenPairs = true
        r.sevenPairsAllowsFourOfKind = true
        r.thirteenOrphans = true
        r.guobiaoSpecials = true
        r.minFan = 8
        r.multipleWinners = false
        return r
    }

    /// 台湾十六张：手牌 16 张，5 组面子 + 1 对，带花，计台。
    static var taiwan: RuleSet {
        var r = RuleSet(variant: .taiwan16, name: "台湾十六张", region: "台湾",
                        summary: "144 张带花 · 16 张手牌 · 可吃碰杠 · 底 + 台",
                        tileSet: TileSetSpec(flowers: true), scoring: .taiwan)
        r.handSize = 16
        r.allowChi = true
        r.flowersAsBonus = true
        r.sevenPairs = false
        r.thirteenOrphans = false
        r.multipleWinners = false
        return r
    }

    /// 港式麻将（三番起胡）。
    static var hongKong: RuleSet {
        var r = cantoneseJiPing
        r.variant = .hongKongOldStyle
        r.name = "港式麻将"
        r.region = "香港"
        r.summary = "144 张带花 · 可吃碰杠 · 三番起胡 · 十番爆棚"
        r.minFan = 3
        r.fanCap = 10
        r.sevenPairs = false
        return r
    }
}
