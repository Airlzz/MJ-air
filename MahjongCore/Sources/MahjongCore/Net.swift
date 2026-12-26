import Foundation

// 联机协议：一条 WebSocket 文本消息 = 一个 JSON。服务器持有牌局，客户端只收自己该看到的。

public let netVersion = 1

public struct RoomSeat: Codable, Sendable, Hashable {
    public var name: String
    public var isBot: Bool
    public var online: Bool
    public var auto: Bool
    public var voice: String
    public var empty: Bool
    /// 选的人物（Guise.wire），老版本没有。
    public var look: String?
    public init(name: String, isBot: Bool = false, online: Bool = true, auto: Bool = false, voice: String = "", empty: Bool = false, look: String? = nil) {
        self.look = look; self.name = name; self.isBot = isBot; self.online = online; self.auto = auto; self.voice = voice; self.empty = empty
    }
}

/// 座位都已经转成“我坐 0 号”的角度。
public struct RoomInfo: Codable, Sendable, Hashable {
    public var code: String
    public var rules: RuleSet
    public var handWash: Bool
    public var seats: [RoomSeat]
    public var iAmHost: Bool
    public var playing: Bool
    /// 我实际坐在哪一方。每个人的背景要不一样，就像真的坐在桌子四边。
    public var mySeat: Int?
    public init(code: String, rules: RuleSet, handWash: Bool, seats: [RoomSeat], iAmHost: Bool, playing: Bool, mySeat: Int? = nil) {
        self.mySeat = mySeat
        self.code = code; self.rules = rules; self.handWash = handWash; self.seats = seats; self.iAmHost = iAmHost; self.playing = playing
    }
}

public enum ClientMessage: Codable, Sendable {
    /// token 是上次服务器发的，用来断线重连。
    case hello(name: String, voice: String, token: String?, version: Int)
    case create(rules: RuleSet, handWash: Bool)
    case join(code: String)
    case match(rules: RuleSet)
    case start
    case leave
    case decide(turn: Int, PlayerDecision)
    /// 这一批动画放完了。
    case seen(seq: Int)
    case nextHand
    case auto(Bool)
    case say(String)
    // 以下 1.0 起
    case look(String)
    /// 等人时换了人物，名字和声音跟着换。
    case rename(name: String, voice: String)
    case chat(String)
    case propose(Motion)
    case vote(id: Int, yes: Bool)
    /// 房主在等人时改设置。
    case retune(rules: RuleSet, handWash: Bool)
    case ping(Int)
}

public enum NetAsk: Codable, Sendable {
    case exchange
    case missingSuit(suggested: Suit)
    case turn(TurnOptions, mustClearSuit: Suit?)
    case claim(tile: Tile, options: [ClaimOption])
}

/// 断线重连时的整桌状态。
public struct TableSnapshot: Codable, Sendable {
    public struct Seat: Codable, Sendable {
        public var hand: [Tile], drawn: Tile?, melds: [Meld], discards: [Tile], flowers: [Tile], winTiles: [Tile]
        public var missing: Suit?, ready: Bool, won: Bool
    }
    public var start: HandStartInfo
    public var wallLeft: [Int]
    public var wallRemaining: Int
    public var seats: [Seat]
    public var indicators: [Tile]
    public var wildKind: TileKind?
    public var treasure: TileKind?
    public var turn: Int
}

public struct NetBatch: Codable, Sendable {
    public var seq: Int
    public var events: [GameEvent]
    public var scores: [Int]
    /// 我现在听什么。
    public var waits: [TileKind]
    public init(seq: Int, events: [GameEvent], scores: [Int], waits: [TileKind]) { self.seq = seq; self.events = events; self.scores = scores; self.waits = waits }
}

public enum ServerMessage: Codable, Sendable {
    case welcome(token: String, version: Int)
    case room(RoomInfo)
    case matching(waiting: Int, seconds: Int)
    case left(reason: String)
    case snapshot(TableSnapshot, scores: [Int], waits: [TileKind])
    case batch(NetBatch)
    /// turn 是这次提问的编号，回答时带回来；seconds 是限时。
    case ask(turn: Int, NetAsk, seconds: Int)
    case askOver
    case said(seat: Int, key: String)
    case error(String)
    // 以下 1.0 起。老客户端认不出来，会直接跳过。
    case chat(seat: Int, text: String)
    case ballot(Ballot)
    case ballotOver(motion: Motion, passed: Bool, note: String)
    /// 这一局作废重来，后面跟着新的一局。
    case voided
    case ledger(MatchLog, rounds: Int)
    /// 一场打完，或者有人离桌。
    case matchOver(MatchLog, reason: String)
    case pong(Int)
}

public enum NetCoder {
    public static func encode<T: Encodable>(_ v: T) -> Data { (try? JSONEncoder().encode(v)) ?? Data() }
    public static func decode<T: Decodable>(_ t: T.Type, _ d: Data) -> T? { try? JSONDecoder().decode(t, from: d) }
}

/// 把牌局翻译成某个座位该看到的样子：座位转到自己是 0 号，牌换成这一局的临时编号，看不到的牌抹掉牌面。
public struct SeatLens: Sendable {
    public let seat: Int
    /// 真编号 → 临时编号。每局重新打乱，从编号推不出是什么牌。
    public let mask: [Int]
    /// 血战里胡的人手牌先不公开；川麻暗杠亮一张。
    public var quietWins = false, showsKong = false
    private let unmask: [Int: Int]

    public init(seat: Int, mask: [Int], rules: RuleSet? = nil) {
        quietWins = rules?.quietWins ?? false; showsKong = rules?.showsConcealedKong ?? false
        self.seat = seat
        self.mask = mask
        unmask = Dictionary(uniqueKeysWithValues: mask.enumerated().map { ($1, $0) })
    }
    public func local(_ s: Int) -> Int { (s - seat + 4) % 4 }
    public func rotate<T>(_ a: [T]) -> [T] { a.count == 4 ? (0..<4).map { a[($0 + seat) % 4] } : a }
    public func open(_ t: Tile) -> Tile { t.id < 0 ? t : Tile(id: mask[t.id], kind: t.kind) }
    public func shut(_ t: Tile) -> Tile { t.id < 0 ? t : Tile(id: mask[t.id], kind: .hidden) }
    public func tile(_ t: Tile, _ visible: Bool) -> Tile { visible ? open(t) : shut(t) }

    /// 客户端发回来的牌 → 真牌。不认识的编号返回 nil。
    public func real(_ t: Tile, in hand: [Tile]) -> Tile? { unmask[t.id].flatMap { id in hand.first { $0.id == id } } }

    func meld(_ m: Meld, owner: Int, all: Bool = false) -> Meld {
        let see = all || !m.isConcealed || owner == seat
        return Meld(kind: m.kind, tiles: m.tiles.enumerated().map { tile($1, see || (showsKong && $0 == 3)) }, claimed: m.claimed.map(open), fromSeat: m.fromSeat.map(local))
    }

    /// showHands：流局要验牌的座位（真实座位号）。
    public func event(_ e: GameEvent, showHands: Set<Int> = []) -> GameEvent {
        switch e {
        case .handStarted(let i):
            return .handStarted(HandStartInfo(handNumber: i.handNumber, dealer: local(i.dealer), dice: i.dice, wallTiles: i.wallTiles.map(shut), roundWind: i.roundWind, wildKind: i.wildKind))
        case .dealt(let s, let ts): return .dealt(seat: local(s), tiles: ts.map { tile($0, s == seat) })
        case .drew(let s, let t, let b): return .drew(seat: local(s), tile: tile(t, s == seat), fromBack: b)
        case .flowerRevealed(let s, let t): return .flowerRevealed(seat: local(s), tile: open(t))
        case .handSorted(let s): return .handSorted(seat: local(s))
        case .exchanged(let off, let given):
            var g: [Int: [Tile]] = [:]
            for (s, ts) in given { g[local(s)] = ts.map { tile($0, s == seat || (s + off) % 4 == seat) } }
            return .exchanged(offset: off, given: g)
        case .missingSuitChosen(let s, let k): return .missingSuitChosen(seat: local(s), suit: k)
        case .discarded(let s, let t): return .discarded(seat: local(s), tile: open(t))
        case .claimed(let s, let o, let m, let f): return .claimed(seat: local(s), option: o, meld: meld(m, owner: s), from: local(f))
        case .kongDeclared(let s, let m): return .kongDeclared(seat: local(s), meld: meld(m, owner: s))
        case .passed(let s): return .passed(seat: local(s))
        case .won(let r): return .won(record(r, secret: quietWins && r.seat != seat))
        case .horsesRevealed(let s, let ts, let h): return .horsesRevealed(seat: local(s), tiles: ts.map(open), hits: h.map(open))
        case .scoreChanged(let c): return .scoreChanged(ScoreChange(deltas: rotate(c.deltas), reason: c.reason))
        case .handEnded(let r): return .handEnded(result(r, show: showHands))
        case .indicatorRevealed(let k, let t, let x): return .indicatorRevealed(kind: k, tile: open(t), target: x)
        case .readyDeclared(let s): return .readyDeclared(seat: local(s))
        case .loneKong(let s, let t): return .loneKong(seat: local(s), tile: open(t))
        case .openingWin(let s, let n): return .openingWin(seat: local(s), names: n)
        case .treasureSet(let s, let k): return .treasureSet(seat: local(s), kind: s == seat ? k : .hidden)
        }
    }
    func record(_ r: WinRecord, secret: Bool = false) -> WinRecord {
        var ev = r.evaluation
        if secret { ev.shape = .standard(Decomposition(pair: r.tile.kind, sets: [])) }          // 牌型里写着整手牌，也不能给
        var x = WinRecord(id: r.id, seat: local(r.seat), fromSeat: r.fromSeat.map(local), tile: open(r.tile), evaluation: ev,
                          concealed: r.concealed.map { tile($0, !secret || $0.id == r.tile.id) }, melds: r.melds.map { meld($0, owner: r.seat, all: !secret) })
        x.horses = r.horses.map(open); x.horseHits = r.horseHits.map(open); x.horsePoints = r.horsePoints
        x.deltas = rotate(r.deltas); x.isRobKong = r.isRobKong
        return x
    }
    func result(_ r: HandResult, show: Set<Int>) -> HandResult {
        let open_ = show.union(r.wins.map(\.seat)).union([seat])
        return HandResult(wins: r.wins.map { record($0) }, isExhaustiveDraw: r.isExhaustiveDraw, deltas: rotate(r.deltas), notes: r.notes, nextDealer: local(r.nextDealer),
                          finalHands: rotate(r.finalHands.enumerated().map { s, h in h.map { tile($0, open_.contains(s)) } }),
                          finalMelds: rotate(r.finalMelds.enumerated().map { s, m in m.map { meld($0, owner: s, all: true) } }))
    }
    public func options(_ o: TurnOptions) -> TurnOptions {
        var x = TurnOptions(seat: 0, canSelfWin: o.canSelfWin, kongKinds: o.kongKinds, discardable: Set(o.discardable.map { mask[$0] }), drawnTile: o.drawnTile.map(open), afterClaim: o.afterClaim)
        x.readyDiscards = Set(o.readyDiscards.map { mask[$0] })
        return x
    }
    /// 玩家的决定换回真牌；牌对不上（作弊或者过期）返回 nil。
    public func decision(_ d: PlayerDecision, hand: [Tile]) -> PlayerDecision? {
        switch d {
        case .exchange(let ts):
            let r = ts.compactMap { real($0, in: hand) }
            return r.count == ts.count ? .exchange(r) : nil
        case .discard(let t): return real(t, in: hand).map { .discard($0) }
        case .ready(let t): return real(t, in: hand).map { .ready($0) }
        default: return d
        }
    }
    public func snapshot(_ g: MahjongGame, start: HandStartInfo) -> TableSnapshot {
        guard case .handStarted(let info) = event(.handStarted(start)) else { fatalError() }
        var drawnID: Int?
        if case .turn(let o) = g.pending { drawnID = o.drawnTile?.id }
        let seats = (0..<4).map { k -> TableSnapshot.Seat in
            let s = (k + seat) % 4, p = g.players[s], mine = s == seat
            let d = p.hand.first { $0.id == drawnID }
            let won = Set(p.winTiles.map(\.id))
            return .init(hand: p.hand.filter { $0.id != d?.id && !won.contains($0.id) }.map { tile($0, mine) }, drawn: d.map { tile($0, mine) }, melds: p.melds.map { meld($0, owner: s) },
                         discards: p.discards.map(open), flowers: (p.flowers + p.loneKongs).map(open), winTiles: p.winTiles.map(open), missing: p.missingSuit, ready: p.ready, won: p.hasWon)
        }
        return TableSnapshot(start: info, wallLeft: g.wall.tiles.indices.filter { !g.wall.taken[$0] }.map { mask[g.wall.tiles[$0].id] }, wallRemaining: g.wall.remaining, seats: seats,
                             indicators: g.indicators.map(open), wildKind: g.wildKind, treasure: g.players[seat].ready ? g.treasure : nil, turn: local(g.currentSeat))
    }
}

public extension GameEvent {
    /// 这条消息里看得到牌面的牌，客户端据此给桌上的牌“开脸”。
    var knownTiles: [Tile] {
        let all: [Tile]
        switch self {
        case .dealt(_, let t): all = t
        case .drew(_, let t, _), .flowerRevealed(_, let t), .discarded(_, let t), .loneKong(_, let t), .indicatorRevealed(_, let t, _): all = [t]
        case .exchanged(_, let g): all = g.values.flatMap { $0 }
        case .claimed(_, _, let m, _), .kongDeclared(_, let m): all = m.tiles
        case .won(let r): all = r.concealed + r.melds.flatMap(\.tiles) + [r.tile]
        case .horsesRevealed(_, let t, _): all = t
        case .handEnded(let r): all = r.finalHands.flatMap { $0 } + r.finalMelds.flatMap { $0.flatMap(\.tiles) }
        default: all = []
        }
        return all.filter { !$0.kind.isHidden }
    }
}
