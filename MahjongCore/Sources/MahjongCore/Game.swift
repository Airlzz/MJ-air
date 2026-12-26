import Foundation

// MARK: - 对外数据结构

public struct PlayerState: Sendable {
    public let seat: Int
    public var name: String
    public var hand: [Tile] = []
    public var melds: [Meld] = []
    /// 河里的牌（被吃碰杠拿走的会移除）。
    public var discards: [Tile] = []
    public var flowers: [Tile] = []
    public var missingSuit: Suit?
    public var hasWon = false
    public var winTiles: [Tile] = []
    public var score: Int
    /// 过水不胡：放弃点炮后，到自己下次摸牌前不能再胡别人打的牌。
    public var passedWinLock = false
    public var drawsTaken = 0
    /// 本局杠钱收入（四川流局“退税”用）。
    public var kongIncome = 0
    // 报听 / 立直
    public var ready = false
    public var doubleReady = false
    public var ippatsu = false
    /// 立直后放过了能胡的牌：这一局只能自摸。
    var furitenForever = false
    /// 打出过的所有牌（被人拿走的也算），日麻振听用。
    var discardHistory: [TileKind] = []
    /// 单张开的杠（武汉红中杠、赖子杠）。
    public var loneKongs: [Tile] = []
    /// 杭州：爆头以后连续打出财神的次数。
    var driftCount = 0
    public var isOpen: Bool { melds.contains { !$0.isConcealed } }

    public init(seat: Int, name: String, score: Int) {
        self.seat = seat
        self.name = name
        self.score = score
    }
}

public enum ClaimOption: Hashable, Sendable, Codable {
    case win
    case kong
    case pong
    case chi(TileKind)   // 顺子最小的那张

    var priority: Int {
        switch self {
        case .win: return 3
        case .kong, .pong: return 2
        case .chi: return 1
        }
    }

    public var label: String {
        switch self {
        case .win: return "胡"
        case .kong: return "杠"
        case .pong: return "碰"
        case .chi: return "吃"
        }
    }
}

public enum PlayerDecision: Hashable, Sendable, Codable {
    case exchange([Tile])
    case missingSuit(Suit)
    case discard(Tile)
    case kong(TileKind)
    case selfWin
    case claim(ClaimOption)
    case pass
    /// 打出这张并报听（立直、敲牌）。
    case ready(Tile)
}

public struct TurnOptions: Sendable, Codable {
    public let seat: Int
    public let canSelfWin: Bool
    public let kongKinds: [TileKind]
    public let discardable: Set<Int>
    public let drawnTile: Tile?
    /// 刚吃/碰完，必须直接出牌。
    public let afterClaim: Bool
    /// 打出哪些牌可以报听 / 立直。
    public var readyDiscards: Set<Int> = []
}

public struct ClaimWindowInfo: Sendable {
    public let tile: Tile
    public let from: Int
    public let isRobKong: Bool
    public let options: [Int: [ClaimOption]]
    public var waiting: Set<Int>
    /// 想吃、但得先等碰杠胡的人表态：他们都不要，才轮到问吃。
    var chiLater: [Int: [ClaimOption]] = [:]
    var responses: [Int: ClaimOption] = [:]
}

public enum Pending: Sendable {
    case idle
    case exchange(waiting: Set<Int>)
    case missingSuit(waiting: Set<Int>)
    case turn(TurnOptions)
    case claim(ClaimWindowInfo)
    case handOver(HandResult)
}

public struct WinRecord: Sendable, Codable, Identifiable {
    public let id: Int
    public let seat: Int
    public let fromSeat: Int?
    public let tile: Tile
    public let evaluation: WinEvaluation
    public let concealed: [Tile]
    public let melds: [Meld]
    public var horses: [Tile] = []
    public var horseHits: [Tile] = []
    public var horsePoints: Int = 0      // 一共中了几马（得分 ×(1 + 中马数)）
    public var deltas: [Int] = [0, 0, 0, 0]
    public var isRobKong = false
    public var isSelfDraw: Bool { fromSeat == nil }
}

public struct ScoreChange: Sendable, Codable {
    public let deltas: [Int]
    public let reason: String
}

public struct HandResult: Sendable, Codable {
    public var wins: [WinRecord]
    public var isExhaustiveDraw: Bool
    public var deltas: [Int]
    public var notes: [String]
    public var nextDealer: Int
    public var finalHands: [[Tile]]
    public var finalMelds: [[Meld]]
}

public struct HandStartInfo: Sendable, Codable {
    public let handNumber: Int
    public let dealer: Int
    public let dice: [Int]
    public let wallTiles: [Tile]
    public let roundWind: TileKind
    public let wildKind: TileKind?
}

public enum IndicatorKind: String, Sendable, Codable { case dora, gold, laizi, chicken }

public enum GameEvent: Sendable, Codable {
    /// 翻出一张指示牌（宝牌指示、开金、翻赖子、翻鸡），wild 是由它定出来的牌。
    case indicatorRevealed(kind: IndicatorKind, tile: Tile, target: TileKind)
    case readyDeclared(seat: Int)
    /// 单张开杠：红中杠、赖子杠。
    case loneKong(seat: Int, tile: Tile)
    /// 长沙起手胡：亮牌收分，牌局继续。
    case openingWin(seat: Int, names: [String])
    /// 东北定宝：只有报了听的人能看。
    case treasureSet(seat: Int, kind: TileKind)
    case handStarted(HandStartInfo)
    case dealt(seat: Int, tiles: [Tile])
    case drew(seat: Int, tile: Tile, fromBack: Bool)
    case flowerRevealed(seat: Int, tile: Tile)
    case handSorted(seat: Int)
    case exchanged(offset: Int, given: [Int: [Tile]])
    case missingSuitChosen(seat: Int, suit: Suit)
    case discarded(seat: Int, tile: Tile)
    case claimed(seat: Int, option: ClaimOption, meld: Meld, from: Int)
    case kongDeclared(seat: Int, meld: Meld)
    case passed(seat: Int)
    case won(WinRecord)
    case horsesRevealed(seat: Int, tiles: [Tile], hits: [Tile])
    case scoreChanged(ScoreChange)
    case handEnded(HandResult)
}

public enum GameError: Error, CustomStringConvertible {
    case notYourTurn
    case illegal(String)

    public var description: String {
        switch self {
        case .notYourTurn: return "现在不是你操作的时候"
        case .illegal(let s): return s
        }
    }
}

/// 给 AI / 客户端看的“这个座位能看到的信息”。不包含别人的暗手。
public struct PlayerView: Sendable {
    public let seat: Int
    public let rules: RuleSet
    public let hand: [Tile]
    public let melds: [[Meld]]
    public let discards: [[Tile]]
    public let flowers: [[Tile]]
    public let missingSuits: [Suit?]
    public let hasWon: [Bool]
    public let wallRemaining: Int
    public let wildKind: TileKind?
    public let seatWinds: [TileKind]
    public let roundWind: TileKind
    public let dealer: Int
    public let discardCount: Int
    public var ready: [Bool] = [false, false, false, false]
    public var indicators: [TileKind] = []
    /// 宝牌：报了听才看得到。
    public var treasure: TileKind?
    public var loneKongs: [[Tile]] = [[], [], [], []]
    public var streak = 0

    /// 自己看得到的每种牌的数量（自己手牌 + 所有副露 + 所有河牌）。
    public var visibleCounts: [Int] {
        var c = Array(repeating: 0, count: 34)
        for t in hand where !t.kind.isFlower { c[t.kind.index] += 1 }
        for ms in melds { for m in ms { for t in m.tiles { c[t.kind.index] += 1 } } }
        for ds in discards { for t in ds where !t.kind.isFlower { c[t.kind.index] += 1 } }
        return c
    }
}

// MARK: - 引擎

/// 一桌麻将。所有规则判断都在这里，界面和 AI 只能通过 submit 提交决定。
public final class MahjongGame: @unchecked Sendable {
    public let rules: RuleSet
    public internal(set) var players: [PlayerState]
    public internal(set) var wall = Wall(tiles: [])
    public internal(set) var dealer: Int
    public internal(set) var roundWind: TileKind = .east
    public private(set) var handNumber = 0
    public internal(set) var wildKind: TileKind?
    public internal(set) var pending: Pending = .idle
    public private(set) var dice: [Int] = [1, 1]
    public internal(set) var currentSeat = 0
    public internal(set) var discardCount = 0
    public private(set) var exchangeOffset = 0

    var rng: SeededRandom
    var lastDrawFromKong = false
    var turnStartedWithKong = false
    var claimsHappened = false
    var winCounter = 0
    var handWins: [WinRecord] = []
    var handDeltas = [0, 0, 0, 0]
    var exchangeSelections: [Int: [Tile]] = [:]
    var pendingAddedKong: (seat: Int, tile: Tile)?
    var dealerPasses = 0
    var notes: [String] = []
    /// 连庄次数（0 = 第一把）。
    public internal(set) var dealerStreak = 0
    /// 桌上没人收的立直棒（分）。
    public internal(set) var pot = 0
    public internal(set) var indicators: [Tile] = []
    public internal(set) var treasure: TileKind?
    var readyTileID: Int?
    var firstChicken: (seat: Int, tile: Int, claimedBy: Int?)?
    var forbiddenAfterClaim: Set<TileKind> = []
    /// 用系统的加密级随机源洗牌。种子只有 64 位，装不下一副牌的全部排列；正式对局都开这个，测试复现时才用种子。
    public var trueRandom = false
    private var before: (scores: [Int], pot: Int)?

    public init(rules: RuleSet, seed: UInt64, names: [String], dealer: Int = 0) {
        self.rules = rules
        self.rng = SeededRandom(seed: seed)
        self.dealer = dealer
        self.players = (0..<4).map { PlayerState(seat: $0, name: names[$0], score: rules.startingScore) }
    }

    // MARK: 查询

    public func seatWind(_ seat: Int) -> TileKind { TileKind(.wind, (seat - dealer + 4) % 4 + 1) }

    public func view(for seat: Int) -> PlayerView {
        PlayerView(seat: seat, rules: rules, hand: players[seat].hand,
                   melds: players.map(\.melds), discards: players.map(\.discards),
                   flowers: players.map(\.flowers), missingSuits: players.map(\.missingSuit),
                   hasWon: players.map(\.hasWon), wallRemaining: wall.remaining, wildKind: wildKind,
                   seatWinds: (0..<4).map(seatWind), roundWind: roundWind, dealer: dealer,
                   discardCount: discardCount, ready: players.map(\.ready), indicators: indicators.map(\.kind),
                   treasure: players[seat].ready ? treasure : nil, loneKongs: players.map(\.loneKongs), streak: dealerStreak)
    }

    public var activeSeats: [Int] { (0..<4).filter { !players[$0].hasWon } }

    func next(after seat: Int) -> Int {
        var s = seat
        for _ in 0..<4 {
            s = (s + 1) % 4
            if !players[s].hasWon { return s }
        }
        return seat
    }

    // MARK: 开局

    public func startHand() -> [GameEvent] {
        handNumber += 1
        var events: [GameEvent] = []
        for i in 0..<4 {
            let p = players[i]
            players[i] = PlayerState(seat: i, name: p.name, score: p.score)
        }
        handWins = []
        handDeltas = [0, 0, 0, 0]
        notes = []
        exchangeSelections = [:]
        pendingAddedKong = nil
        lastDrawFromKong = false
        turnStartedWithKong = false
        claimsHappened = false
        discardCount = 0
        winCounter = 0
        indicators = []
        treasure = nil
        readyTileID = nil
        firstChicken = nil
        forbiddenAfterClaim = []

        before = (players.map(\.score), pot)
        var tiles = rules.tileSet.makeTiles()
        if trueRandom {
            var os = SystemRandomNumberGenerator()
            tiles.shuffle(using: &os)
            rng = SeededRandom(seed: os.next())                 // 骰子和补牌也换一套
        } else { tiles.shuffle(using: &rng) }
        wall = Wall(tiles: tiles, reserved: rules.deadWallSize)
        dice = [rng.dice(), rng.dice()]
        wildKind = rules.effectiveWildcard(flipped: nil)

        events.append(.handStarted(HandStartInfo(handNumber: handNumber, dealer: dealer, dice: dice,
                                                 wallTiles: tiles, roundWind: roundWind, wildKind: wildKind)))

        // 发牌：每人每次抓 4 张抓三轮，再每人 1 张，庄家多抓 1 张
        for _ in 0..<3 {
            for k in 0..<4 {
                let seat = (dealer + k) % 4
                var got: [Tile] = []
                for _ in 0..<4 { if let t = wall.drawFront() { got.append(t.tile) } }
                players[seat].hand += got
                events.append(.dealt(seat: seat, tiles: got))
            }
        }
        let extra = rules.handSize - 12
        for k in 0..<4 {
            let seat = (dealer + k) % 4
            var got: [Tile] = []
            for _ in 0..<extra { if let t = wall.drawFront() { got.append(t.tile) } }
            players[seat].hand += got
            events.append(.dealt(seat: seat, tiles: got))
        }
        if let t = wall.drawFront() {
            players[dealer].hand.append(t.tile)
            events.append(.dealt(seat: dealer, tiles: [t.tile]))
        }

        // 开局补花：从庄家开始轮流补
        if rules.flowersAsBonus {
            var changed = true
            while changed {
                changed = false
                for k in 0..<4 {
                    let seat = (dealer + k) % 4
                    let flowers = players[seat].hand.filter { rules.isBonus($0.kind) }
                    for f in flowers {
                        players[seat].hand.removeAll { $0.id == f.id }
                        players[seat].flowers.append(f)
                        events.append(.flowerRevealed(seat: seat, tile: f))
                        if let t = wall.drawBack() {
                            players[seat].hand.append(t.tile)
                            events.append(.drew(seat: seat, tile: t.tile, fromBack: true))
                            changed = true
                        }
                    }
                }
            }
        }

        events += revealIndicators()

        for s in 0..<4 {
            players[s].hand = players[s].hand.sortedForHand(wildcard: wildKind)
            events.append(.handSorted(seat: s))
        }
        if rules.openingWins { events += openingWins() }

        if rules.exchangeThree {
            pending = .exchange(waiting: Set(0..<4))
        } else if rules.requireMissingSuit {
            pending = .missingSuit(waiting: Set(0..<4))
        } else {
            beginDealerTurn()
        }
        return events
    }

    func beginDealerTurn() {
        currentSeat = dealer
        let drawn = players[dealer].hand.last
        pending = .turn(turnOptions(seat: dealer, drawn: drawn, afterClaim: false))
    }

    // MARK: 提交决定

    @discardableResult
    public func submit(_ decision: PlayerDecision, seat: Int) throws -> [GameEvent] {
        switch pending {
        case .exchange(let waiting):
            guard waiting.contains(seat), case .exchange(let tiles) = decision else { throw GameError.notYourTurn }
            try validateExchange(tiles, seat: seat)
            exchangeSelections[seat] = tiles
            var w = waiting
            w.remove(seat)
            if w.isEmpty { return performExchange() }
            pending = .exchange(waiting: w)
            return []

        case .missingSuit(let waiting):
            guard waiting.contains(seat), case .missingSuit(let suit) = decision else { throw GameError.notYourTurn }
            guard rules.tileSet.suitsPresent.contains(suit) else { throw GameError.illegal("没有这门花色") }
            players[seat].missingSuit = suit
            var w = waiting
            w.remove(seat)
            if w.isEmpty {
                let events: [GameEvent] = (0..<4).map { .missingSuitChosen(seat: $0, suit: players[$0].missingSuit!) }
                beginDealerTurn()
                return events
            }
            pending = .missingSuit(waiting: w)
            return []

        case .turn(let opts):
            guard opts.seat == seat else { throw GameError.notYourTurn }
            switch decision {
            case .discard(let tile):
                guard opts.discardable.contains(tile.id) else { throw GameError.illegal("这张牌现在不能打") }
                return discard(tile, seat: seat)
            case .kong(let kind):
                guard opts.kongKinds.contains(kind) else { throw GameError.illegal("不能杠") }
                return declareSelfKong(kind, seat: seat)
            case .ready(let tile):
                guard opts.readyDiscards.contains(tile.id) else { throw GameError.illegal("打这张还听不了") }
                return declareReady(tile, seat: seat)
            case .selfWin:
                guard opts.canSelfWin else { throw GameError.illegal("还不能胡") }
                return selfWin(seat: seat, tile: opts.drawnTile ?? players[seat].hand.last!)
            default:
                throw GameError.illegal("请出牌")
            }

        case .claim(var window):
            guard window.waiting.contains(seat) else { throw GameError.notYourTurn }
            let available = window.options[seat] ?? []
            switch decision {
            case .pass:
                if available.contains(.win) { passWin(seat) }
            case .claim(let opt):
                guard available.contains(opt) else { throw GameError.illegal("不能\(opt.label)") }
                window.responses[seat] = opt
                if opt != .win && available.contains(.win) { passWin(seat) }
            default:
                throw GameError.illegal("请选择")
            }
            window.waiting.remove(seat)
            if window.waiting.isEmpty { return resolveClaims(window) }
            pending = .claim(window)
            return []

        case .idle, .handOver:
            throw GameError.notYourTurn
        }
    }

    // MARK: 换三张

    func validateExchange(_ tiles: [Tile], seat: Int) throws {
        guard tiles.count == 3 else { throw GameError.illegal("要选三张") }
        let ids = Set(players[seat].hand.map(\.id))
        guard tiles.allSatisfy({ ids.contains($0.id) }) else { throw GameError.illegal("牌不在手上") }
        guard Set(tiles.map(\.kind.suit)).count == 1, tiles[0].kind.isNumbered else {
            throw GameError.illegal("换三张必须是同一花色")
        }
    }

    func performExchange() -> [GameEvent] {
        exchangeOffset = [1, 2, 3][Int(rng.next() % 3)]
        var given: [Int: [Tile]] = [:]
        for s in 0..<4 {
            let out = exchangeSelections[s]!
            players[s].hand.removeAll { t in out.contains { $0.id == t.id } }
            given[s] = out
        }
        for s in 0..<4 {
            let to = (s + exchangeOffset) % 4
            players[to].hand += given[s]!
        }
        var events: [GameEvent] = [.exchanged(offset: exchangeOffset, given: given)]
        for s in 0..<4 {
            players[s].hand = players[s].hand.sortedForHand(wildcard: wildKind)
            events.append(.handSorted(seat: s))
        }
        if rules.requireMissingSuit {
            pending = .missingSuit(waiting: Set(0..<4))
        } else {
            beginDealerTurn()
        }
        return events
    }

    // MARK: 摸牌

    func draw(seat: Int, fromBack: Bool) -> [GameEvent] {
        var events: [GameEvent] = []
        currentSeat = seat
        var useBack = fromBack
        while true {
            guard let got = useBack ? wall.drawBack() : wall.drawFront() else {
                return events + endHand(exhausted: true)
            }
            let tile = got.tile
            events.append(.drew(seat: seat, tile: tile, fromBack: useBack))
            if rules.isBonus(tile.kind) {
                players[seat].flowers.append(tile)
                events.append(.flowerRevealed(seat: seat, tile: tile))
                useBack = true   // 补花从牌尾补
                continue
            }
            players[seat].hand.append(tile)
            players[seat].drawsTaken += 1
            players[seat].passedWinLock = false
            lastDrawFromKong = fromBack
            turnStartedWithKong = fromBack
            pending = .turn(turnOptions(seat: seat, drawn: tile, afterClaim: false))
            return events
        }
    }

    // MARK: 回合选项

    func naturalCount(_ kind: TileKind, seat: Int) -> Int {
        players[seat].hand.filter { $0.kind == kind }.count
    }

    func turnOptions(seat: Int, drawn: Tile?, afterClaim: Bool) -> TurnOptions {
        let p = players[seat]
        var canWin = false
        var kongs: [TileKind] = []
        if !afterClaim {
            if let t = drawn ?? p.hand.last {
                canWin = evaluateWin(seat: seat, tile: t, concealed: p.hand, selfDraw: true) != nil
            }
            if rules.allowKong && wall.remaining > 0 && !p.ready {
                var counts: [TileKind: Int] = [:]
                for t in p.hand { counts[t.kind, default: 0] += 1 }
                for (k, n) in counts where n == 4 && k != wildKind && k.suit != p.missingSuit && !k.isFlower {
                    kongs.append(k)
                }
                for m in p.melds where m.kind == .pong && p.hand.contains(where: { $0.kind == m.baseKind }) {
                    kongs.append(m.baseKind)
                }
                for k in rules.loneKongKinds + (rules.scoring == .wuhan ? [wildKind].compactMap { $0 } : []) where p.hand.contains(where: { $0.kind == k }) { kongs.append(k) }
                kongs.sort()
            } else if rules.ready == .riichi, p.ready, wall.remaining > 0, let d = drawn, let k = riichiConcealedKong(seat: seat, drawn: d) {
                kongs = [k]
            }
        }
        var discardable = Set(p.hand.map(\.id))
        if let miss = p.missingSuit {
            let que = p.hand.filter { $0.kind.suit == miss }
            if !que.isEmpty { discardable = Set(que.map(\.id)) }
        }
        if p.ready, let d = drawn { discardable = [d.id] }          // 报了听只能摸什么打什么
        let locked = Set(rules.loneKongKinds + (rules.scoring == .wuhan ? [wildKind].compactMap { $0 } : []))
        if !locked.isEmpty {                                        // 红中、赖子不能当普通牌打，只能杠
            let ok = Set(p.hand.filter { !locked.contains($0.kind) }.map(\.id))
            if !discardable.intersection(ok).isEmpty { discardable.formIntersection(ok) }
        }
        if afterClaim, !forbiddenAfterClaim.isEmpty {               // 日麻不能吃了马上打同一张
            let ok = Set(p.hand.filter { !forbiddenAfterClaim.contains($0.kind) }.map(\.id))
            if !ok.isEmpty { discardable.formIntersection(ok) }
        }
        var out = TurnOptions(seat: seat, canSelfWin: canWin, kongKinds: kongs, discardable: discardable,
                              drawnTile: drawn, afterClaim: afterClaim)
        if rules.ready != .none, !p.ready { out.readyDiscards = readyDiscards(seat: seat, from: discardable) }
        return out
    }

    /// 评估“如果 seat 胡这张牌”值多少；不能胡返回 nil。
    public func evaluateWin(seat: Int, tile: Tile, concealed: [Tile], selfDraw: Bool,
                            robKong: Bool = false, afterKongDiscard: Bool = false,
                            situational: Bool = true, assumeReady: Bool = false) -> WinEvaluation? {
        let p = players[seat]
        if rules.ready == .required && !p.ready && !assumeReady { return nil }
        // 东北摸宝：摸到宝牌，当成自己听的任意一张
        if rules.treasure, situational, selfDraw, p.ready, let t = treasure, tile.kind == t, let ev = treasureWin(seat: seat, tile: tile, concealed: concealed) { return ev }
        var ctx = WinContext(rules: rules, concealed: concealed.map(\.kind), melds: p.melds,
                             winningTile: tile.kind, selfDraw: selfDraw)
        ctx.wildKind = wildKind
        ctx.missingSuit = p.missingSuit
        ctx.seatWind = seatWind(seat)
        ctx.roundWind = roundWind
        ctx.flowers = p.flowers.map(\.kind)
        ctx.robKong = robKong
        ctx.afterKongDiscard = afterKongDiscard
        ctx.isDealer = seat == dealer
        ctx.ready = p.ready || assumeReady
        ctx.doubleReady = p.doubleReady
        ctx.ippatsu = p.ippatsu && situational
        ctx.streak = dealerStreak
        ctx.loneKongs = p.loneKongs.map(\.kind)
        ctx.drift = p.driftCount
        ctx.dora = indicators.map(\.kind)
        if rules.scoring == .riichi, p.ready { ctx.ura = uraIndicators() }
        // 和绝张：除了这张，场上已经亮出三张
        var seen = 0
        for pl in players {
            seen += pl.discards.filter { $0.kind == tile.kind && $0.id != tile.id }.count
            seen += pl.melds.flatMap(\.tiles).filter { $0.kind == tile.kind && $0.id != tile.id }.count
        }
        ctx.lastOfKind = seen >= 3
        guard situational else { return Scorer.evaluate(ctx) }
        ctx.kongReplacement = selfDraw && lastDrawFromKong
        ctx.lastTile = wall.remaining == 0
        let noActionYet = !claimsHappened
        if selfDraw && seat == dealer && discardCount == 0 && noActionYet { ctx.heavenly = true }
        if selfDraw && seat != dealer && p.drawsTaken == 1 && noActionYet && p.discards.isEmpty
            && discardCount < 4 { ctx.earthly = true }
        return Scorer.evaluate(ctx)
    }

    // MARK: 出牌

    func discard(_ tile: Tile, seat: Int) -> [GameEvent] {
        players[seat].hand.removeAll { $0.id == tile.id }
        players[seat].hand = players[seat].hand.sortedForHand(wildcard: wildKind)
        players[seat].discards.append(tile)
        players[seat].discardHistory.append(tile.kind)
        if players[seat].ippatsu && readyTileID != tile.id { players[seat].ippatsu = false }
        if rules.scoring == .hangzhou { players[seat].driftCount = tile.kind == wildKind ? players[seat].driftCount + 1 : 0 }
        if rules.scoring == .guiyang, tile.kind == TileKind(.tiao, 1), firstChicken == nil { firstChicken = (seat, tile.id, nil) }
        discardCount += 1
        let afterKong = turnStartedWithKong
        lastDrawFromKong = false
        turnStartedWithKong = false
        var events: [GameEvent] = [.discarded(seat: seat, tile: tile)]

        var options: [Int: [ClaimOption]] = [:]
        let lastTile = wall.remaining == 0
        for s in activeSeats where s != seat {
            var opts: [ClaimOption] = []
            let p = players[s]
            if rules.allowDiscardWin && !p.passedWinLock && !p.furitenForever {
                if (rules.scoring != .riichi || !isFuriten(s)), evaluateWin(seat: s, tile: tile, concealed: p.hand + [tile], selfDraw: false,
                               afterKongDiscard: afterKong) != nil {
                    opts.append(.win)
                } else if rules.scoring == .riichi, isShapeWin(s, tile) {
                    passWin(s)          // 形状胡了但没役或振听：同巡内也不能再荣和
                }
            }
            let claimable = !p.ready && !rules.loneKongKinds.contains(tile.kind) && (tile.kind != wildKind || rules.wildcardCanBeClaimed)
                && tile.kind.suit != p.missingSuit && !lastTile
            if claimable {
                let n = naturalCount(tile.kind, seat: s)
                if rules.allowKong && n == 3 && wall.remaining > 0 { opts.append(.kong) }
                if rules.allowPong && n >= 2 { opts.append(.pong) }
                if rules.allowChi && s == next(after: seat) && tile.kind.isNumbered {
                    for start in chiStarts(for: tile.kind, hand: p.hand) { opts.append(.chi(start)) }
                }
            }
            if !opts.isEmpty { options[s] = opts }
        }
        if options.isEmpty {
            events += draw(seat: next(after: seat), fromBack: false)
        } else {
            // 碰、杠、胡都比吃大：别人还能碰的时候先不问吃，免得点了吃又被人碰走
            func isChi(_ o: ClaimOption) -> Bool { if case .chi = o { return true }; return false }
            let strong = Set(options.filter { !$0.value.allSatisfy(isChi) }.keys)
            var later: [Int: [ClaimOption]] = [:]
            for (s, o) in options where !strong.subtracting([s]).isEmpty && o.contains(where: isChi) {
                later[s] = o.filter(isChi)
                let rest = o.filter { !isChi($0) }
                options[s] = rest.isEmpty ? nil : rest
            }
            var w = ClaimWindowInfo(tile: tile, from: seat, isRobKong: false, options: options, waiting: Set(options.keys))
            w.chiLater = later
            pending = .claim(w)
            pendingDiscardAfterKong = afterKong
        }
        return events
    }

    var pendingDiscardAfterKong = false

    func chiStarts(for kind: TileKind, hand: [Tile]) -> [TileKind] {
        let r = kind.rank
        let kinds = Set(hand.map(\.kind).filter { $0 != wildKind })
        var out: [TileKind] = []
        for start in max(1, r - 2)...min(r, 7) {
            let need = (start..<(start + 3)).filter { $0 != r }.map { TileKind(kind.suit, $0) }
            if need.allSatisfy({ kinds.contains($0) }) { out.append(TileKind(kind.suit, start)) }
        }
        return out
    }

    // MARK: 吃碰杠胡结算

    func resolveClaims(_ window: ClaimWindowInfo) -> [GameEvent] {
        var events: [GameEvent] = []
        let order = (1...3).map { (window.from + $0) % 4 }
        let winners = order.filter { window.responses[$0] == .win }

        if !winners.isEmpty {
            let chosen = rules.multipleWinners ? winners : [winners[0]]
            claimsHappened = true
            if rules.scoring == .riichi, window.tile.id == readyTileID {      // 立直宣言牌被荣和：棒子退回
                players[window.from].score += 1000; handDeltas[window.from] += 1000; pot -= 1000
                events.append(.scoreChanged(ScoreChange(deltas: (0..<4).map { $0 == window.from ? 1000 : 0 }, reason: "立直不成立，退回供托")))
            }
            if window.isRobKong, let pk = pendingAddedKong {
                players[pk.seat].hand.removeAll { $0.id == pk.tile.id }
                pendingAddedKong = nil
            } else {
                players[window.from].discards.removeAll { $0.id == window.tile.id }
            }
            for w in chosen {
                let concealed = players[w].hand + [window.tile]
                guard let ev = evaluateWin(seat: w, tile: window.tile, concealed: concealed, selfDraw: false,
                                           robKong: window.isRobKong,
                                           afterKongDiscard: !window.isRobKong && pendingDiscardAfterKong) else { continue }
                events += recordWin(seat: w, from: window.from, tile: window.tile, evaluation: ev,
                                    concealed: concealed, robKong: window.isRobKong)
            }
            if shouldContinueAfterWin() {
                let last = chosen.max { a, b in (a - window.from + 4) % 4 < (b - window.from + 4) % 4 }!
                events += draw(seat: next(after: last), fromBack: false)
            } else {
                events += endHand(exhausted: false)
            }
            return events
        }

        if window.isRobKong, let pk = pendingAddedKong {
            pendingAddedKong = nil
            events += completeAddedKong(seat: pk.seat, tile: pk.tile)
            return events
        }

        if window.responses.values.contains(where: { $0 != .win }) {
            for i in 0..<4 { players[i].ippatsu = false }
            if let f = firstChicken, f.tile == window.tile.id, let c = order.first(where: { window.responses[$0] != nil }) { firstChicken = (f.seat, f.tile, c) }
        }
        forbiddenAfterClaim = []
        // 杠/碰优先于吃
        if let s = order.first(where: { window.responses[$0] == .kong }) {
            claimsHappened = true
            let own = players[s].hand.filter { $0.kind == window.tile.kind }.prefix(3)
            players[s].hand.removeAll { t in own.contains { $0.id == t.id } }
            players[window.from].discards.removeAll { $0.id == window.tile.id }
            let meld = Meld(kind: .kong(.exposed), tiles: Array(own) + [window.tile], claimed: window.tile, fromSeat: window.from)
            players[s].melds.append(meld)
            events.append(.claimed(seat: s, option: .kong, meld: meld, from: window.from))
            if rules.scoring == .riichi { events += addDora() }
            events += kongPayment(seat: s, kind: .exposed, from: window.from)
            events += draw(seat: s, fromBack: true)
            return events
        }
        if let s = order.first(where: { window.responses[$0] == .pong }) {
            claimsHappened = true
            let own = players[s].hand.filter { $0.kind == window.tile.kind }.prefix(2)
            players[s].hand.removeAll { t in own.contains { $0.id == t.id } }
            players[window.from].discards.removeAll { $0.id == window.tile.id }
            let meld = Meld(kind: .pong, tiles: Array(own) + [window.tile], claimed: window.tile, fromSeat: window.from)
            players[s].melds.append(meld)
            currentSeat = s
            events.append(.claimed(seat: s, option: .pong, meld: meld, from: window.from))
            if rules.scoring == .riichi { forbiddenAfterClaim = [window.tile.kind] }
            pending = .turn(turnOptions(seat: s, drawn: nil, afterClaim: true))
            return events
        }
        if let s = order.first(where: { if case .chi = window.responses[$0] { return true }; return false }),
           case .chi(let start)? = window.responses[s] {
            claimsHappened = true
            var used: [Tile] = []
            for r in start.rank..<(start.rank + 3) {
                let k = TileKind(start.suit, r)
                if k == window.tile.kind { continue }
                if let t = players[s].hand.first(where: { $0.kind == k && !used.contains($0) }) { used.append(t) }
            }
            players[s].hand.removeAll { t in used.contains { $0.id == t.id } }
            players[window.from].discards.removeAll { $0.id == window.tile.id }
            let meld = Meld(kind: .chi, tiles: used + [window.tile], claimed: window.tile, fromSeat: window.from)
            players[s].melds.append(meld)
            currentSeat = s
            events.append(.claimed(seat: s, option: .chi(start), meld: meld, from: window.from))
            if rules.scoring == .riichi {
                forbiddenAfterClaim = [window.tile.kind]
                let r = window.tile.kind.rank
                if r == start.rank, r + 3 <= 9 { forbiddenAfterClaim.insert(TileKind(start.suit, r + 3)) }
                if r == start.rank + 2, r - 3 >= 1 { forbiddenAfterClaim.insert(TileKind(start.suit, r - 3)) }
            }
            pending = .turn(turnOptions(seat: s, drawn: nil, afterClaim: true))
            return events
        }

        // 碰杠胡都不要，轮到问吃
        if !window.chiLater.isEmpty {
            pending = .claim(ClaimWindowInfo(tile: window.tile, from: window.from, isRobKong: false, options: window.chiLater, waiting: Set(window.chiLater.keys)))
            return events
        }
        // 都不要
        events += draw(seat: next(after: window.from), fromBack: false)
        return events
    }

    // MARK: 自己杠

    func declareSelfKong(_ kind: TileKind, seat: Int) -> [GameEvent] {
        if rules.loneKongKinds.contains(kind) || (rules.scoring == .wuhan && kind == wildKind), let t = players[seat].hand.first(where: { $0.kind == kind }) {
            players[seat].hand.removeAll { $0.id == t.id }
            players[seat].loneKongs.append(t)
            claimsHappened = true
            return [.loneKong(seat: seat, tile: t)] + draw(seat: seat, fromBack: true)
        }
        for i in 0..<4 { players[i].ippatsu = false }
        if let idx = players[seat].melds.firstIndex(where: { $0.kind == .pong && $0.baseKind == kind }),
           let tile = players[seat].hand.first(where: { $0.kind == kind }) {
            _ = idx
            // 补杠：先看有没有人抢杠胡
            if rules.allowRobKong {
                var options: [Int: [ClaimOption]] = [:]
                for s in activeSeats where s != seat && !players[s].passedWinLock {
                    if evaluateWin(seat: s, tile: tile, concealed: players[s].hand + [tile], selfDraw: false, robKong: true) != nil {
                        options[s] = [.win]
                    }
                }
                if !options.isEmpty {
                    pendingAddedKong = (seat, tile)
                    pending = .claim(ClaimWindowInfo(tile: tile, from: seat, isRobKong: true, options: options,
                                                     waiting: Set(options.keys)))
                    return []
                }
            }
            return completeAddedKong(seat: seat, tile: tile)
        }
        // 暗杠
        let four = players[seat].hand.filter { $0.kind == kind }
        players[seat].hand.removeAll { $0.kind == kind }
        let meld = Meld(kind: .kong(.concealed), tiles: four, claimed: nil, fromSeat: nil)
        players[seat].melds.append(meld)
        claimsHappened = true
        var events: [GameEvent] = [.kongDeclared(seat: seat, meld: meld)]
        if rules.scoring == .riichi { events += addDora() }
        events += kongPayment(seat: seat, kind: .concealed, from: nil)
        events += draw(seat: seat, fromBack: true)
        return events
    }

    func completeAddedKong(seat: Int, tile: Tile) -> [GameEvent] {
        guard let idx = players[seat].melds.firstIndex(where: { $0.kind == .pong && $0.baseKind == tile.kind }) else { return [] }
        players[seat].hand.removeAll { $0.id == tile.id }
        var meld = players[seat].melds[idx]
        meld = Meld(kind: .kong(.added), tiles: meld.tiles + [tile], claimed: meld.claimed, fromSeat: meld.fromSeat)
        players[seat].melds[idx] = meld
        claimsHappened = true
        var events: [GameEvent] = [.kongDeclared(seat: seat, meld: meld)]
        if rules.scoring == .riichi { events += addDora() }
        events += kongPayment(seat: seat, kind: .added, from: nil)
        events += draw(seat: seat, fromBack: true)
        return events
    }

    // MARK: 自摸

    func selfWin(seat: Int, tile: Tile) -> [GameEvent] {
        let concealed = players[seat].hand
        guard let ev = evaluateWin(seat: seat, tile: tile, concealed: concealed, selfDraw: true) else { return [] }
        claimsHappened = true
        var events = recordWin(seat: seat, from: nil, tile: tile, evaluation: ev, concealed: concealed, robKong: false)
        if shouldContinueAfterWin() {
            events += draw(seat: next(after: seat), fromBack: false)
        } else {
            events += endHand(exhausted: false)
        }
        return events
    }

    func shouldContinueAfterWin() -> Bool {
        rules.bloodBattle && activeSeats.count >= 2 && wall.remaining > 0
    }

    // MARK: 计分

    func apply(_ deltas: [Int], reason: String) -> [GameEvent] {
        guard deltas.contains(where: { $0 != 0 }) else { return [] }
        for i in 0..<4 {
            players[i].score += deltas[i]
            handDeltas[i] += deltas[i]
        }
        return [.scoreChanged(ScoreChange(deltas: deltas, reason: reason))]
    }

    func kongPayment(seat: Int, kind: KongKind, from: Int?) -> [GameEvent] {
        let base = rules.baseScore
        var d = [0, 0, 0, 0]
        let others = activeSeats.filter { $0 != seat }
        switch rules.scoring {
        case .cantonese, .guobiao, .taiwan, .riichi, .shanghai, .wuhan, .changsha, .hangzhou, .fuzhou, .guiyang, .wuxi:
            return []            // 不当场收杠钱（算进番里，或者像贵阳那样局末一起算）
        case .dongbei:
            for o in others { d[o] -= (kind == .concealed ? 2 : 1) * base; d[seat] += (kind == .concealed ? 2 : 1) * base }
        case .sichuan:
            switch kind {
            case .exposed: if let f = from { d[f] -= 2 * base; d[seat] += 2 * base }
            case .concealed: for o in others { d[o] -= 2 * base; d[seat] += 2 * base }
            case .added: for o in others { d[o] -= base; d[seat] += base }
            }
        case .hongzhong, .guangdongTuidao:
            switch kind {
            case .exposed: if let f = from { d[f] -= 3 * base; d[seat] += 3 * base }
            case .concealed: for o in others { d[o] -= 2 * base; d[seat] += 2 * base }
            case .added: for o in others { d[o] -= base; d[seat] += base }
            }
        }
        players[seat].kongIncome += d[seat]
        let name: String
        switch (rules.scoring, kind) {
        case (.sichuan, .concealed): name = "下雨（暗杠）"
        case (.sichuan, _): name = "刮风（明杠）"
        case (_, .concealed): name = "暗杠"
        case (_, .added): name = "补杠"
        case (_, .exposed): name = "明杠"
        }
        return apply(d, reason: "\(players[seat].name) \(name)")
    }

    func horseHits(_ horses: [Tile], winner: Int) -> [Tile] {
        switch rules.scoring {
        case .hongzhong:
            // 抓码：1、5、9 和红中为中码
            return horses.filter { $0.kind == .red || ($0.kind.isNumbered && [1, 5, 9].contains($0.kind.rank)) }
        default:
            // 买马：按庄家起逆时针数，马牌点数对应赢家的座位
            let pos = (winner - dealer + 4) % 4 // 0 = 庄
            return horses.filter { t in
                let k = t.kind
                let p: Int
                if k.isNumbered { p = (k.rank - 1) % 4 }
                else if k.suit == .wind { p = k.rank - 1 }
                else { p = k.rank - 1 } // 中=庄 发=下家 白=对家
                return p == pos
            }
        }
    }

    func recordWin(seat: Int, from: Int?, tile: Tile, evaluation: WinEvaluation,
                           concealed: [Tile], robKong: Bool) -> [GameEvent] {
        winCounter += 1
        players[seat].hasWon = rules.bloodBattle ? true : players[seat].hasWon
        players[seat].winTiles.append(tile)
        var record = WinRecord(id: winCounter, seat: seat, fromSeat: from, tile: tile, evaluation: evaluation,
                               concealed: concealed, melds: players[seat].melds)
        record.isRobKong = robKong
        var events: [GameEvent] = []

        var multiplier = 1
        let hasWild = concealed.contains { $0.kind == wildKind }, streak = seat == dealer ? dealerStreak : 0
        let draws = rules.supportsHorses && rules.scoring != .changsha ? rules.horsesToDraw(hasWild: hasWild, dealerStreak: streak) : 0
        if draws > 0 {
            let horses = wall.revealForHorses(draws)
            if rules.streakMode == 2, streak > 0 { notes.append("连庄 \(streak)，多抓 \(min(10, streak * 2)) 马") }
            let hits = rules.horseAllHit ? horses : horseHits(horses, winner: seat)
            // 爆炸马：几点就算几马，字牌和红中算 10
            let points = rules.horseAllHit ? horses.reduce(0) { $0 + ($1.kind.isNumbered ? $1.kind.rank : 10) } : hits.count
            record.horses = horses
            record.horseHits = hits
            record.horsePoints = points
            multiplier = 1 + points
        }

        let pts = evaluation.pointsPerPayer * multiplier
        /// 连庄加分：和庄家之间的输赢，每连一庄多一分（跟着马一起翻）。
        func share(_ p: Int) -> Int { pts + (rules.streakMode == 1 && (seat == dealer || p == dealer) ? dealerStreak * multiplier : 0) }
        if rules.streakMode == 1, dealerStreak > 0 { notes.append("连庄 \(dealerStreak)，庄家输赢加 \(dealerStreak) 分") }
        var d = [0, 0, 0, 0]
        let payers = (0..<4).filter { $0 != seat && !(rules.bloodBattle && players[$0].hasWon) }
        if rules.scoring == .changsha, rules.horseCount > 0 {
            record.horses = wall.revealForHorses(rules.horseCount)      // 扎鸟：谁家中鸟谁那份翻倍
            record.horseHits = record.horses.filter { t in let s = birdSeat(t); return s == seat || (from == nil ? payers.contains(s) : s == from) }
            record.horsePoints = record.horseHits.count
        }
        if let local = localPayments(winner: seat, from: from, evaluation: evaluation, robKong: robKong, birds: record.horses, payers: payers) {
            d = local
        } else if rules.scoring == .guobiao {
            // 国标：点和者付 8+番，其余两家各付 8；自摸三家各付 8+番
            for p in payers {
                let pay = (from == nil || p == from) ? 8 + pts : 8
                d[p] -= pay
                d[seat] += pay
            }
        } else if let f = from {
            let pay: Int
            switch rules.scoring {
            case .cantonese: pay = share(f) * 2
            case .hongzhong, .guangdongTuidao: pay = robKong ? payers.reduce(0) { $0 + share($1) } : share(f)          // 抢杠一家包
            default: pay = pts
            }
            d[f] -= pay
            d[seat] += pay
        } else {
            for p in payers {
                d[p] -= share(p)
                d[seat] += share(p)
            }
        }
        record.deltas = d
        if !rules.bloodBattle { players[seat].hasWon = true }
        handWins.append(record)
        events.append(.won(record))
        if !record.horses.isEmpty { events.append(.horsesRevealed(seat: seat, tiles: record.horses, hits: record.horseHits)) }   // 先胡牌，再抓马
        events += apply(d, reason: "\(players[seat].name) \(from == nil ? "自摸" : "胡牌")")
        return events
    }

    // MARK: 结束

    func endHand(exhausted: Bool) -> [GameEvent] {
        var events: [GameEvent] = []
        if exhausted && rules.scoring == .sichuan {
            events += sichuanDrawSettlement()
        }
        if exhausted && handWins.isEmpty { notes.append("流局") }
        if rules.scoring == .riichi, exhausted { events += riichiDrawPayments() }
        if rules.scoring == .guiyang { events += chickenSettlement(exhausted: exhausted && handWins.isEmpty) }

        // 下一局庄家
        var nextDealer = dealer
        switch rules.scoring {
        case .sichuan:
            if let first = handWins.first {
                let sameTime = handWins.filter { $0.fromSeat != nil && $0.fromSeat == first.fromSeat && $0.tile.id == first.tile.id }
                nextDealer = sameTime.count > 1 ? first.fromSeat! : first.seat
            }
        case .hongzhong:
            if let first = handWins.first { nextDealer = first.seat }
        case .guangdongTuidao, .cantonese, .taiwan:
            if let first = handWins.first, first.seat != dealer {
                nextDealer = (dealer + 1) % 4
            }
        case .guobiao:
            nextDealer = (dealer + 1) % 4   // 国标每局轮庄
        case .riichi:
            let stays = handWins.isEmpty ? isTenpai(dealer) : handWins.contains { $0.seat == dealer }
            nextDealer = stays ? dealer : (dealer + 1) % 4
        case .shanghai, .dongbei, .fuzhou:                     // 庄家胡或流局连庄，否则下家坐庄
            if !handWins.isEmpty, !handWins.contains(where: { $0.seat == dealer }) { nextDealer = (dealer + 1) % 4 }
        case .wuxi:                                            // 谁胡谁坐庄；一炮多响由庄家的下家坐
            if handWins.count > 1 { nextDealer = (dealer + 1) % 4 } else if let w = handWins.first { nextDealer = w.seat }
        case .wuhan, .changsha, .hangzhou, .guiyang:           // 谁胡谁坐庄；一炮多响放炮的坐庄
            if handWins.count > 1, let f = handWins[0].fromSeat { nextDealer = f } else if let w = handWins.first { nextDealer = w.seat }
        }
        if rules.scoring == .riichi { dealerStreak = (nextDealer == dealer || handWins.isEmpty) ? dealerStreak + 1 : 0 }
        else { dealerStreak = nextDealer == dealer ? dealerStreak + 1 : 0 }
        if nextDealer != dealer && ![.sichuan, .hongzhong, .wuhan, .changsha, .hangzhou, .guiyang, .wuxi].contains(rules.scoring) {
            dealerPasses += 1
            if dealerPasses % 4 == 0 { roundWind = roundWind.successor }
        }
        let result = HandResult(wins: handWins, isExhaustiveDraw: exhausted && handWins.isEmpty,
                                deltas: handDeltas, notes: notes, nextDealer: nextDealer,
                                finalHands: players.map(\.hand), finalMelds: players.map(\.melds))
        pending = .handOver(result)
        events.append(.handEnded(result))
        return events
    }

    /// 四川流局：查花猪、查大叫、退税。
    func sichuanDrawSettlement() -> [GameEvent] {
        var events: [GameEvent] = []
        let active = activeSeats
        guard active.count >= 2 else { return [] }
        let maxPoints = rules.baseScore << max(rules.fanCap, 1)

        var flowerPigs: [Int] = []
        var ready: [Int: Int] = [:]   // seat -> 最大可胡分
        var notReady: [Int] = []
        for s in active {
            let p = players[s]
            if let m = p.missingSuit, p.hand.contains(where: { $0.kind.suit == m }) || p.melds.contains(where: { $0.baseKind.suit == m }) {
                flowerPigs.append(s)
                continue
            }
            var best = 0
            for k in rules.tileSet.kinds where k.suit != p.missingSuit {
                let fake = Tile(id: -1, kind: k)
                if let ev = evaluateWin(seat: s, tile: fake, concealed: p.hand + [fake], selfDraw: false, situational: false) {
                    best = max(best, ev.pointsPerPayer)
                }
            }
            if best > 0 { ready[s] = best } else { notReady.append(s) }
        }

        var d = [0, 0, 0, 0]
        for pig in flowerPigs {
            for o in active where o != pig && !flowerPigs.contains(o) {
                d[pig] -= maxPoints
                d[o] += maxPoints
            }
        }
        if !flowerPigs.isEmpty {
            notes.append("查花猪：\(flowerPigs.map { players[$0].name }.joined(separator: "、"))")
            events += apply(d, reason: "查花猪")
            d = [0, 0, 0, 0]
        }
        for nr in notReady + flowerPigs {
            for (r, pts) in ready {
                d[nr] -= pts
                d[r] += pts
            }
        }
        if !ready.isEmpty && !(notReady + flowerPigs).isEmpty {
            notes.append("查大叫：\((notReady + flowerPigs).map { players[$0].name }.joined(separator: "、")) 未听牌")
            events += apply(d, reason: "查大叫")
        }
        // 退税：没听牌的人把本局杠钱退回去
        d = [0, 0, 0, 0]
        for nr in notReady + flowerPigs where players[nr].kongIncome > 0 {
            let refund = players[nr].kongIncome
            let others = active.filter { $0 != nr }
            guard !others.isEmpty else { continue }
            let each = refund / others.count
            for o in others { d[o] += each }
            d[nr] -= each * others.count
        }
        if d.contains(where: { $0 != 0 }) {
            notes.append("退税")
            events += apply(d, reason: "退税")
        }
        return events
    }

    /// 开始下一局（庄家按上一局结果轮换）。
    /// 重新搅乱随机源：每局开始前由外部给一个系统级真随机种子，上一局的牌推不出下一局。
    public func reseed(_ seed: UInt64) { rng = SeededRandom(seed: seed ^ rng.next()) }

    /// 大家同意重洗：这一局作废，分数退回开局前，庄家不变，重新洗牌发牌。
    public func redeal() -> [GameEvent] {
        if let b = before { for s in 0..<4 { players[s].score = b.scores[s] }; pot = b.pot }
        handNumber -= 1
        return startHand()
    }
    public func startNextHand() -> [GameEvent] {
        if case .handOver(let r) = pending { dealer = r.nextDealer }
        return startHand()
    }
}
