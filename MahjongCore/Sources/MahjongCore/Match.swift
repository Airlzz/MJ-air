import Foundation

// 一场牌（好几局）的设置和总账。

public extension RuleSet {
    /// 一场几局的可选项，0 = 不限。
    static let roundChoices = [1, 4, 8, 16, 0]
    static let timeChoices = [15, 30, 60, 120]
    /// 总局数；0 = 一直打下去。
    var totalRounds: Int { max(0, rounds ?? 0) }
    /// 出牌限时（秒），只有联机用。
    var turnTime: Int { turnSeconds ?? 30 }
    /// 这种玩法能调哪些参数。固定规则的（国标、日麻等）不乱开，免得算出来的分不对。
    var canCapFan: Bool { [.sichuan, .cantonese, .wuhan, .dongbei].contains(scoring) }
    var capChoices: [Int] {
        switch scoring {
        case .sichuan: return [3, 4, 5, 6]
        case .cantonese: return [8, 10, 13]
        default: return [5, 6, 8]
        }
    }
    var canSetMinFan: Bool { scoring == .cantonese || scoring == .guobiao }
    var minFanChoices: [Int] { scoring == .guobiao ? [1, 6, 8] : [0, 1, 3, 5] }
    var canToggleDiscardWin: Bool { [.hongzhong, .guangdongTuidao].contains(scoring) }
    var canToggleMultiple: Bool { [.sichuan, .hongzhong, .guangdongTuidao, .cantonese, .taiwan].contains(scoring) }
    var canToggleSevenPairs: Bool { [.sichuan, .hongzhong, .guangdongTuidao, .dongbei, .wuxi].contains(scoring) }
    var canToggleRobKong: Bool { [.hongzhong, .guangdongTuidao].contains(scoring) }
    var canToggleExchange: Bool { scoring == .sichuan }
    var horseChoices: [Int] { scoring == .hongzhong ? [0, 4, 6, 8] : scoring == .changsha ? [0, 2, 4, 6] : [0, 2, 4, 6, 8] }

    /// 只收允许改的参数，别的一律用预设：改过的客户端也开不出歪规则。
    static func sanitized(_ r: RuleSet) -> RuleSet {
        var x = RuleSet.preset(r.variant)
        if x.supportsHorses {
            x.horseAllHit = r.horseAllHit && x.scoring != .changsha
            x.horseCount = x.horseAllHit ? 1 : x.horseChoices.contains(r.horseCount) ? r.horseCount : x.horseCount
        }
        if x.canBonusStreak, let b = r.streakBonus, (0...2).contains(b) { x.streakBonus = b == 2 && (x.horseAllHit || x.horseCount == 0) ? 1 : b }      // 没有按张抓的马可加，就加分
        if x.canCapFan, x.capChoices.contains(r.fanCap) { x.fanCap = r.fanCap }
        if x.canSetMinFan, x.minFanChoices.contains(r.minFan) { x.minFan = r.minFan }
        if x.canToggleDiscardWin { x.allowDiscardWin = r.allowDiscardWin }
        if x.canToggleMultiple { x.multipleWinners = r.multipleWinners }
        if x.canToggleSevenPairs { x.sevenPairs = r.sevenPairs }
        if x.canToggleRobKong { x.allowRobKong = r.allowRobKong }
        if x.canToggleExchange { x.exchangeThree = r.exchangeThree }
        if let n = r.rounds { x.rounds = min(99, max(0, n)) }
        if let t = r.turnSeconds { x.turnSeconds = min(120, max(10, t)) }
        return x
    }

    /// 参数清单：开局前确认、结算表表头都用它。
    var parameters: [(String, String)] {
        var o: [(String, String)] = [("局数", totalRounds == 0 ? "不限" : "\(totalRounds) 局")]
        if supportsHorses { o.append((scoring == .changsha ? "扎鸟" : "抓马", horseText)) }
        if canBonusStreak { o.append(("连庄加码", ["不加", "加分", "加马"][streakMode])) }
        if fanCap > 0, canCapFan { o.append(("封顶", "\(fanCap) 番")) }
        if canSetMinFan { o.append(("起胡", minFan == 0 ? "不限" : "\(minFan) 番")) }
        o.append(("胡法", allowDiscardWin ? "自摸、点炮" : "只能自摸"))
        if allowDiscardWin { o.append(("多家胡", multipleWinners ? "一炮多响" : "截胡")) }
        if canToggleRobKong { o.append(("抢杠", allowRobKong ? "可以" : "不可以")) }
        if canToggleSevenPairs { o.append(("七对", sevenPairs ? "算" : "不算")) }
        if canToggleExchange { o.append(("换三张", exchangeThree ? "换" : "不换")) }
        return o
    }
}

/// 一个人在这一场里的数据。
public struct PlayerTally: Codable, Sendable, Hashable {
    public var wins = 0, selfDraws = 0, dealIns = 0, robbed = 0
    public var kongs = 0, concealedKongs = 0, calls = 0
    public var ready = 0
    public var bestFan = 0, bestName = "", bestGain = 0, worstLoss = 0
    /// 分从哪来、到哪去：胡牌、杠、马（鸟）、其他。
    public var byWin = 0, byKong = 0, byOther = 0
    public init() {}
}

/// 一局的账。
public struct HandEntry: Codable, Sendable, Hashable, Identifiable {
    public struct Win: Codable, Sendable, Hashable {
        public var seat: Int, from: Int?, fan: Int, points: Int, names: [String], horses: Int, robKong: Bool
    }
    public struct Flow: Codable, Sendable, Hashable { public var reason: String, deltas: [Int] }
    public var number: Int, dealer: Int, wins: [Win], draw: Bool, deltas: [Int], flows: [Flow], notes: [String]
    public var id: Int { number }
}

/// 一场牌的总账：看事件记账，客户端和服务器用同一份。
public struct MatchLog: Codable, Sendable, Hashable {
    public private(set) var hands: [HandEntry] = []
    public private(set) var tallies = Array(repeating: PlayerTally(), count: 4)
    public var start: Int
    private var number = 0, dealer = 0
    private var flows: [HandEntry.Flow] = []
    private var pendingTallies = Array(repeating: PlayerTally(), count: 4)

    public init(start: Int) { self.start = start }

    public mutating func note(_ events: [GameEvent]) {
        for e in events {
            switch e {
            case .handStarted(let i): number = i.handNumber; dealer = i.dealer; flows = []; pendingTallies = tallies
            case .claimed(let s, let o, _, _): pendingTallies[s].calls += 1; if case .kong = o { pendingTallies[s].kongs += 1 }
            case .kongDeclared(let s, let m): pendingTallies[s].kongs += 1; if m.isConcealed { pendingTallies[s].concealedKongs += 1 }
            case .loneKong(let s, _): pendingTallies[s].kongs += 1
            case .readyDeclared(let s): pendingTallies[s].ready += 1
            case .scoreChanged(let c):
                flows.append(.init(reason: c.reason, deltas: c.deltas))
                let win = c.reason.contains("自摸") || c.reason.contains("胡"), kong = c.reason.contains("杠")
                for s in 0..<4 { if win { pendingTallies[s].byWin += c.deltas[s] } else if kong { pendingTallies[s].byKong += c.deltas[s] } else { pendingTallies[s].byOther += c.deltas[s] } }
            case .handEnded(let r):
                guard hands.last?.number != number else { break }                      // 重连会补发一次
                for w in r.wins {
                    pendingTallies[w.seat].wins += 1
                    if w.isSelfDraw { pendingTallies[w.seat].selfDraws += 1 }
                    if let f = w.fromSeat { pendingTallies[f].dealIns += 1; if w.isRobKong { pendingTallies[f].robbed += 1 } }
                    if w.evaluation.cappedFan > pendingTallies[w.seat].bestFan || pendingTallies[w.seat].bestName.isEmpty {
                        pendingTallies[w.seat].bestFan = w.evaluation.cappedFan
                        pendingTallies[w.seat].bestName = w.evaluation.items.max { $0.fan < $1.fan }?.name ?? "平胡"
                    }
                }
                for s in 0..<4 {
                    pendingTallies[s].bestGain = max(pendingTallies[s].bestGain, r.deltas[s])
                    pendingTallies[s].worstLoss = min(pendingTallies[s].worstLoss, r.deltas[s])
                }
                tallies = pendingTallies
                hands.append(HandEntry(number: number, dealer: dealer, wins: r.wins.map { w in
                    .init(seat: w.seat, from: w.fromSeat, fan: w.evaluation.cappedFan, points: w.deltas.isEmpty ? 0 : w.deltas[w.seat], names: w.evaluation.items.map(\.name), horses: w.horsePoints, robKong: w.isRobKong)
                }, draw: r.isExhaustiveDraw, deltas: r.deltas, flows: flows, notes: r.notes))
            default: break
            }
        }
    }
    /// 这一局作废（投票重洗）：没进账的都不算。
    public mutating func void() { pendingTallies = tallies; flows = [] }
    public var totals: [Int] { (0..<4).map { s in start + hands.reduce(0) { $0 + $1.deltas[s] } } }
    /// 每局打完后的累计分，画走势用。
    public func curve(_ s: Int) -> [Int] { var t = start; return [t] + hands.map { t += $0.deltas[s]; return t } }

    /// 转成“我坐 0 号”的角度。
    public func seen(from seat: Int) -> MatchLog {
        func turn<T>(_ a: [T]) -> [T] { a.count == 4 ? (0..<4).map { a[($0 + seat) % 4] } : a }
        func local(_ s: Int) -> Int { (s - seat + 4) % 4 }
        var x = self
        x.tallies = turn(tallies); x.pendingTallies = turn(pendingTallies); x.dealer = local(dealer)
        x.flows = flows.map { .init(reason: $0.reason, deltas: turn($0.deltas)) }
        x.hands = hands.map { h in
            var y = h
            y.dealer = local(h.dealer); y.deltas = turn(h.deltas); y.flows = h.flows.map { .init(reason: $0.reason, deltas: turn($0.deltas)) }
            y.wins = h.wins.map { w in var z = w; z.seat = local(w.seat); z.from = w.from.map(local); return z }
            return y
        }
        return x
    }
}

/// 要大家一起同意的事。
public enum Motion: Codable, Sendable, Hashable {
    /// 这一局作废，重新洗牌。
    case redeal
    /// 再加几局。
    case extend(Int)
    public var title: String {
        switch self {
        case .redeal: return "重新洗牌"
        case .extend(let n): return "再加 \(n) 局"
        }
    }
}
/// 投票进行到哪了。votes 按“我坐 0 号”排：nil 还没表态。
public struct Ballot: Codable, Sendable, Hashable {
    public var id: Int, motion: Motion, from: Int, votes: [Bool?], seconds: Int
    public init(id: Int, motion: Motion, from: Int, votes: [Bool?], seconds: Int) { self.id = id; self.motion = motion; self.from = from; self.votes = votes; self.seconds = seconds }
}
