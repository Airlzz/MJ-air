import Foundation
import MahjongCore

/// 一个连上来的人。断线以后对象还留着，凭 token 回来接着用。
@MainActor
public final class Player {
    public let token: String
    public var name: String
    public var voice: String
    public var link: ((ServerMessage) -> Void)?
    public weak var room: Room?
    /// 第几次连上来。旧连接晚一步断开时，靠它认出来，别把新连接也清掉。
    public private(set) var epoch = 0
    /// 1.0 起的客户端（会发自己选的人物），看得懂投票、聊天、总账。
    var modern = false
    var look: String?
    var lastChat = Date.distantPast
    func plug(_ l: @escaping (ServerMessage) -> Void) { epoch += 1; link = l }
    public var online: Bool { link != nil }
    init(token: String, name: String, voice: String) { self.token = token; self.name = name; self.voice = voice }
    func send(_ m: ServerMessage) { link?(m) }
    func sendNew(_ m: ServerMessage) { if modern { link?(m) } }
}

/// 各种等待时间（秒）。测试时全部调短。
public struct Pace: Sendable {
    public var claim = 12.0, choose = 45.0, next = 25.0
    /// nil = 按房间设置的出牌限时。
    public var turn: Double?
    /// 最后一局打完，留给大家商量加不加局。
    public var final = 45.0
    /// 投票多久没表态算不同意。
    public var ballot = 25.0
    /// 提问跟动画同时发出去，多给几秒让手机把动画放完。
    public var grace = 4.0
    /// 还没开打时掉线，位子留多久。
    public var hold = 45.0
    /// 等客户端把动画放完，最多等这么久。
    public var seen = 25.0, opening = 75.0
    public var think: ClosedRange<Double> = 0.7...2.0
    public var react: ClosedRange<Double> = 0.35...0.8
    public var abandoned = 180.0
    public init() {}
    public static var instant: Pace { var p = Pace(); p.turn = 4; p.claim = 4; p.choose = 4; p.next = 0.2; p.final = 0.6; p.ballot = 1; p.grace = 0; p.hold = 0.3; p.seen = 2; p.opening = 2; p.think = 0...0.001; p.react = 0...0.001; p.abandoned = 3; return p }
}

@MainActor
public final class Room {
    public let code: String
    public private(set) var rules: RuleSet
    private(set) var handWash: Bool
    let pace: Pace
    private(set) var players: [Player?] = [nil, nil, nil, nil]
    private var bots: [(name: String, look: String, voice: String)?] = [nil, nil, nil, nil]
    private var auto = [false, false, false, false]
    private var misses = [0, 0, 0, 0]
    private weak var host: Player?
    public private(set) var playing = false
    public private(set) var game: MahjongGame?
    public private(set) var handsPlayed = 0
    var onEmpty: (() -> Void)?

    private var ais: [MahjongAI] = [0, 0, 2, 1].map { MahjongAI(personality: AIPersonality.presets[$0]) }
    private var mask: [Int] = []
    private var start: HandStartInfo?
    private var seq = 0
    private var seen = [0, 0, 0, 0]
    private var seenWaiter: CheckedContinuation<Void, Never>?
    private struct Pending { let id: Int; let ask: NetAsk; let until: Date; let done: CheckedContinuation<PlayerDecision?, Never> }
    private var asks: [Int: Pending] = [:]
    private var askID = 0
    private var wantNext: Set<Int> = []
    private var nextWaiter: CheckedContinuation<Void, Never>?
    private var loop: Task<Void, Never>?
    private var aloneSince: Date?
    private var log = MatchLog(start: 0)
    private struct Vote { let id: Int; let motion: Motion; let from: Int; var yes: [Bool?]; let until: Date }
    private var vote: Vote?
    private var voteID = 0
    private var refused: [Int: Date] = [:]
    private var redealing = false
    /// 电脑补位时坐谁。
    static let extras: [(name: String, look: String, voice: String)] = [("王叔", "seat1_suit", "dashu"), ("李姐", "seat2_yuki", "ajie"), ("阿强", "seat3_qiang", "xiaoge"), ("小紫", "f03", "wenrou"), ("阿月", "f08", "wenrou"), ("方姐", "f11", "ajie"), ("赵老师", "teacher", "ajie"), ("陈大厨", "chef", "ajie"), ("阿杰", "m09", "cixing"), ("阿龙", "m10", "xiaoge"), ("老教授", "m03", "shifu"), ("老顾", "m05", "shifu"), ("阿飞", "m04", "xiaoge"), ("老孟", "m14", "dashu"), ("吴总", "fatboss", "dashu"), ("铁柱", "beardy", "xiaoge")]

    init(code: String, rules: RuleSet, handWash: Bool, pace: Pace) {
        self.code = code; self.rules = rules; self.handWash = handWash; self.pace = pace
    }

    // MARK: 进出

    var humans: [Int] { (0..<4).filter { players[$0] != nil } }
    func seat(of p: Player) -> Int? { players.firstIndex { $0 === p } }

    private func number(_ p: Player) {
        let taken = Set(humans.map { players[$0]! }.filter { $0 !== p }.map(\.name))
        if taken.contains(p.name) { p.name = (2...9).lazy.map { String(p.name.prefix(7)) + "\($0)" }.first { !taken.contains($0) } ?? p.name }
    }
    @discardableResult
    func join(_ p: Player) -> Bool {
        if seat(of: p) != nil { return true }
        guard !playing, let s = [0, 2, 1, 3].first(where: { players[$0] == nil }) else { return false }
        // 两个人重名就加个数字，不然桌上分不清谁是谁
        number(p)
        players[s] = p
        p.room = self
        if host == nil { host = p }
        announce()
        return true
    }
    func leave(_ p: Player) {
        guard let s = seat(of: p) else { return }
        p.room = nil
        players[s] = nil
        if host === p { host = humans.first.flatMap { players[$0] } }
        answer(s, nil)
        if humans.isEmpty { close(); return }
        if playing { finish("\(p.name) 离开了，牌局结束") } else { announce() }         // 有人走，这一场就到此为止
    }
    /// 一场打完：总账发给每个人，房间留着，想接着打可以再开。
    func finish(_ why: String) {
        guard playing else { return }
        loop?.cancel(); loop = nil
        playing = false; vote = nil; redealing = false
        for s in 0..<4 { answer(s, nil) }
        seenWaiter?.resume(); seenWaiter = nil
        nextWaiter?.resume(); nextWaiter = nil
        for s in humans {
            let p = players[s]!
            if p.modern { p.send(.matchOver(log.seen(from: s), reason: why)) } else { p.room = nil; players[s] = nil; p.send(.left(reason: why)) }
        }
        game = nil; start = nil; mask = []; auto = [false, false, false, false]; misses = [0, 0, 0, 0]
        bots = [nil, nil, nil, nil]; aloneSince = nil
        for s in humans where !players[s]!.online { players[s]!.room = nil; players[s] = nil }
        if host == nil || seat(of: host!) == nil { host = humans.first.flatMap { players[$0] } }
        if humans.isEmpty { close() } else { announce() }
    }
    /// 掉线：位子留着，电脑先代打。
    func dropped(_ p: Player) {
        guard let s = seat(of: p) else { return }
        if !playing {                                          // 等人时信号闪一下不丢位子，太久没回来才让出来
            announce()
            let e = p.epoch
            Task { [weak self, weak p] in
                try? await Task.sleep(for: .seconds(self?.pace.hold ?? 0))
                guard let self, let p, p.epoch == e, !p.online, !self.playing, self.seat(of: p) != nil else { return }
                self.leave(p)
            }
            return
        }
        answer(s, nil)
        if !humans.contains(where: { players[$0]!.online }) { aloneSince = Date() }
        announce(); tickSeen(); tickNext()
    }
    /// 重连：补一份整桌状态。
    func returned(_ p: Player) {
        guard let s = seat(of: p) else { return }
        aloneSince = nil
        auto[s] = false; misses[s] = 0
        number(p)
        announce()
        guard playing, let g = game, let start, !mask.isEmpty else { return }
        let lens = SeatLens(seat: s, mask: mask, rules: rules)
        p.send(.snapshot(lens.snapshot(g, start: start), scores: lens.rotate(g.players.map(\.score)), waits: waits(s)))
        p.sendNew(.ledger(log.seen(from: s), rounds: rules.totalRounds))
        if let v = vote { p.sendNew(.ballot(ballot(v, for: s))) }
        seen[s] = seq
        if case .handOver(let r) = g.pending { p.send(.batch(NetBatch(seq: seq, events: [lens.event(.handEnded(r), showHands: showing(r))], scores: lens.rotate(g.players.map(\.score)), waits: []))) }
        if let a = asks[s] { p.send(.ask(turn: a.id, a.ask, seconds: max(1, Int(a.until.timeIntervalSinceNow)))) }
        tickSeen()
    }
    func close() {
        loop?.cancel()
        playing = false
        for s in 0..<4 { answer(s, nil) }
        seenWaiter?.resume(); seenWaiter = nil
        nextWaiter?.resume(); nextWaiter = nil
        for s in humans { players[s]?.room = nil; players[s]?.send(.left(reason: "房间解散了")) }
        players = [nil, nil, nil, nil]
        onEmpty?()
        onEmpty = nil
    }

    func info(for s: Int) -> RoomInfo {
        let all = (0..<4).map { k -> RoomSeat in
            if let p = players[k] { return RoomSeat(name: p.name, online: p.online, auto: auto[k], voice: p.voice, look: p.look) }
            if let b = bots[k] { return RoomSeat(name: b.name, isBot: true, voice: b.voice, look: b.look) }
            return RoomSeat(name: "", empty: true)
        }
        return RoomInfo(code: code, rules: rules, handWash: handWash, seats: (0..<4).map { all[($0 + s) % 4] }, iAmHost: host === players[s], playing: playing, mySeat: s)
    }
    func announce() { for s in humans { players[s]!.send(.room(info(for: s))) } }

    // MARK: 客户端消息

    func handle(_ m: ClientMessage, from p: Player) {
        guard let s = seat(of: p) else { return }
        switch m {
        case .start: if host === p, !playing { begin() }
        case .decide(let turn, let d):
            guard let a = asks[s], a.id == turn, let g = game else { return }
            guard let real = SeatLens(seat: s, mask: mask, rules: rules).decision(d, hand: g.players[s].hand) else { p.send(.error("这张牌现在不能打")); return }
            misses[s] = 0
            answer(s, real)
        case .seen(let n): seen[s] = max(seen[s], n); tickSeen()
        case .nextHand: wantNext.insert(s); tickNext()
        case .auto(let on):
            auto[s] = on; misses[s] = 0
            if on { answer(s, nil) }
            announce()
        case .look(let l): if l.count <= 40, l.utf8.allSatisfy({ $0 < 128 }) { p.look = l; announce() }
        case .rename(let n, let v):
            let n = String(n.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8))
            if !playing, !n.isEmpty { p.name = n; p.voice = String(v.prefix(16)); number(p); announce() }
        case .retune(let r, let wash): if host === p, !playing { rules = RuleSet.sanitized(r); handWash = wash; announce() }
        case .chat(let t):
            let x = String(t.trimmingCharacters(in: .whitespacesAndNewlines).filter { !$0.isNewline }.prefix(40))
            guard !x.isEmpty, Date().timeIntervalSince(p.lastChat) > 0.6 else { return }
            p.lastChat = Date()
            for h in humans where h != s { players[h]!.sendNew(.chat(seat: (s - h + 4) % 4, text: x)) }
        case .propose(let m): propose(m, by: s)
        case .vote(let id, let yes): if vote?.id == id, vote?.yes[s] == nil { vote?.yes[s] = yes; tally() }
        case .say(let k): for h in humans where h != s && k.count < 24 { players[h]!.send(.said(seat: (s - h + 4) % 4, key: k)) }
        default: break
        }
    }
    private func answer(_ s: Int, _ d: PlayerDecision?) {
        guard let a = asks.removeValue(forKey: s) else { return }
        players[s]?.send(.askOver)
        a.done.resume(returning: d)
    }

    // MARK: 牌局

    func begin() {
        guard !playing else { return }
        playing = true
        let looks = humans.compactMap { players[$0]!.look }
        var spare = Self.extras.filter { e in !looks.contains { $0.contains(":\(e.look):") } }.shuffled()
        for s in 0..<4 where players[s] == nil { bots[s] = spare.removeFirst() }
        game = MahjongGame(rules: rules, seed: .random(in: .min ... .max), names: (0..<4).map { players[$0]?.name ?? bots[$0]!.name }, dealer: Int.random(in: 0..<4))
        game!.trueRandom = true
        log = MatchLog(start: rules.startingScore)
        handsPlayed = 0; seq = 0; seen = [0, 0, 0, 0]; redealing = false; vote = nil; refused = [:]
        announce()
        loop = Task { [weak self] in await self?.run() }
    }

    private func run() async {
        guard let g = game else { return }
        var events = g.startHand()
        while !Task.isCancelled {
            if case .handStarted(let i)? = events.first {
                mask = Array(0..<i.wallTiles.count).shuffled()              // 每局换一套临时编号
                start = i
            }
            let opening = events.contains { if case .handStarted = $0 { return true }; return false }
            log.note(events)
            broadcast(events)
            // 开局、结算要等齐；平时允许慢一拍，下一个人不用干等别人的动画
            var over = false
            if case .handOver = g.pending { over = true }
            await everyoneSeen(limit: opening ? pace.opening : pace.seen, lag: opening || over ? 0 : 1)
            if Task.isCancelled { return }
            if redealing, !over { events = restart(g); continue }
            redealing = false
            if let t = aloneSince, Date().timeIntervalSince(t) > pace.abandoned { close(); return }
            if case .handOver = g.pending {
                handsPlayed += 1
                let last = rules.totalRounds > 0 && handsPlayed >= rules.totalRounds
                await everyoneReadyForNext(last ? pace.final : pace.next)
                if Task.isCancelled { return }
                while vote != nil, !Task.isCancelled { try? await Task.sleep(for: .seconds(0.1)) }      // 正在投票加局，等结果
                if Task.isCancelled { return }
                if rules.totalRounds > 0, handsPlayed >= rules.totalRounds { finish("\(rules.totalRounds) 局打完了"); return }
                g.reseed(.random(in: .min ... .max))
                events = g.startNextHand()
            } else {
                events = await step(g)
                if Task.isCancelled { return }
                if redealing {
                    if case .handOver = g.pending { redealing = false } else { events = restart(g) }
                }
            }
        }
    }
    private func restart(_ g: MahjongGame) -> [GameEvent] {
        redealing = false
        log.void()
        for s in humans { players[s]!.sendNew(.voided) }
        return g.redeal()
    }

    // MARK: 投票

    private func propose(_ m: Motion, by s: Int) {
        guard playing, vote == nil, let g = game, let p = players[s] else { return }
        var over = false
        if case .handOver = g.pending { over = true }
        switch m {
        case .redeal:
            guard !over else { return }
            if let t = refused[s], Date().timeIntervalSince(t) < 30 { p.send(.error("刚被否决过，等一会儿再提")); return }
        case .extend(let n): guard over, rules.totalRounds > 0, (1...16).contains(n) else { return }
        }
        voteID += 1
        // 电脑、掉线的人不拦着大家
        vote = Vote(id: voteID, motion: m, from: s, yes: (0..<4).map { $0 == s || players[$0]?.online != true || !players[$0]!.modern ? true : nil }, until: Date().addingTimeInterval(pace.ballot))
        let id = voteID
        Task { try? await Task.sleep(for: .seconds(self.pace.ballot)); if self.vote?.id == id { self.settle(false, "有人没表态") } }
        tally()
    }
    private func ballot(_ v: Vote, for s: Int) -> Ballot {
        Ballot(id: v.id, motion: v.motion, from: (v.from - s + 4) % 4, votes: (0..<4).map { v.yes[($0 + s) % 4] }, seconds: max(1, Int(v.until.timeIntervalSinceNow.rounded())))
    }
    private func tally() {
        guard let v = vote else { return }
        for s in humans { players[s]!.sendNew(.ballot(ballot(v, for: s))) }
        if let no = v.yes.firstIndex(of: false) { settle(false, "\(players[no]?.name ?? "有人") 不同意") }
        else if v.yes.allSatisfy({ $0 == true }) { settle(true, "全部同意") }
    }
    private func settle(_ passed: Bool, _ note: String) {
        guard let v = vote else { return }
        vote = nil
        if !passed { refused[v.from] = Date() }
        for s in humans { players[s]!.sendNew(.ballotOver(motion: v.motion, passed: passed, note: note)) }
        guard passed else { return }
        switch v.motion {
        case .redeal:
            redealing = true
            for s in 0..<4 { answer(s, nil) }
            seenWaiter?.resume(); seenWaiter = nil
        case .extend(let n):
            rules.rounds = rules.totalRounds + n
            announce()
            nextWaiter?.resume(); nextWaiter = nil
        }
    }

    private func showing(_ r: HandResult) -> Set<Int> {
        guard let g = game else { return [] }
        let tenpai = Set((0..<4).filter { s in g.players[s].ready || r.notes.contains { $0.hasPrefix("听牌") && $0.contains(g.players[s].name) } })
        return rules.seatsToShow(draw: r.isExhaustiveDraw, tenpai: tenpai)
    }
    private func broadcast(_ events: [GameEvent]) {
        guard let g = game, !events.isEmpty else { return }
        seq += 1
        var show = Set<Int>()
        for case .handEnded(let r) in events { show = showing(r) }
        for s in humans where players[s]!.online {
            let lens = SeatLens(seat: s, mask: mask, rules: rules)
            players[s]!.send(.batch(NetBatch(seq: seq, events: events.map { lens.event($0, showHands: show) }, scores: lens.rotate(g.players.map(\.score)), waits: waits(s))))
        }
    }
    private func waits(_ s: Int) -> [TileKind] {
        guard let g = game else { return [] }
        let p = g.players[s]
        guard p.hand.count % 3 == 1, !p.hasWon else { return [] }
        let j = p.hand.filter { $0.kind == g.wildKind }.count
        guard HandAnalyzer.shanten(TileCounts(p.hand.map(\.kind).filter { $0 != g.wildKind }), jokers: j, meldCount: p.melds.count, rules: rules) <= 0 else { return [] }
        return g.liveWaits(seat: s, hand: p.hand)
    }

    /// 大家的动画都放完了再往下走；太慢的不等。
    private var lag = 0
    private func everyoneSeen(limit: Double, lag k: Int) async {
        lag = k
        if caughtUp { return }
        let timer = Task { try? await Task.sleep(for: .seconds(limit)); if !Task.isCancelled { self.seenWaiter?.resume(); self.seenWaiter = nil } }
        await withCheckedContinuation { seenWaiter = $0 }
        timer.cancel()
    }
    private var caughtUp: Bool { humans.allSatisfy { !players[$0]!.online || seen[$0] >= seq - lag } }
    private func tickSeen() { if caughtUp { seenWaiter?.resume(); seenWaiter = nil } }

    private func everyoneReadyForNext(_ limit: Double) async {
        wantNext = []
        let timer = Task { try? await Task.sleep(for: .seconds(limit)); if !Task.isCancelled { self.nextWaiter?.resume(); self.nextWaiter = nil } }
        await withCheckedContinuation { nextWaiter = $0 }
        timer.cancel()
    }
    private func tickNext() {
        guard nextWaiter != nil, humans.allSatisfy({ !players[$0]!.online || wantNext.contains($0) }) else { return }
        nextWaiter?.resume(); nextWaiter = nil
    }

    private func isHuman(_ s: Int) -> Bool { players[s]?.online == true && !auto[s] }

    /// 问一个真人。超时、掉线、托管都返回 nil，由电脑代打。
    private func ask(_ s: Int, _ q: NetAsk, _ seconds: Double) async -> PlayerDecision? {
        guard isHuman(s) else { return nil }
        askID += 1
        let id = askID
        let timer = Task {
            try? await Task.sleep(for: .seconds(seconds + self.pace.grace))
            guard !Task.isCancelled, self.asks[s]?.id == id else { return }
            self.misses[s] += 1
            if self.misses[s] >= 2, !self.auto[s] { self.auto[s] = true; self.announce() }        // 连着两次没反应：托管
            self.answer(s, nil)
        }
        let d = await withCheckedContinuation { c in
            asks[s] = Pending(id: id, ask: q, until: Date().addingTimeInterval(seconds + pace.grace), done: c)
            players[s]!.send(.ask(turn: id, q, seconds: Int(seconds)))
        }
        timer.cancel()
        return d
    }
    private func pause(_ r: ClosedRange<Double>) async { try? await Task.sleep(for: .seconds(Double.random(in: r))) }

    private func step(_ g: MahjongGame) async -> [GameEvent] {
        switch g.pending {
        case .exchange(let w):
            return await collect(w) { s in
                if case .exchange(let t)? = await self.ask(s, .exchange, self.pace.choose), let e = try? g.submit(.exchange(t), seat: s) { return e }
                return (try? g.submit(.exchange(self.ais[s].chooseExchange(view: g.view(for: s))), seat: s)) ?? []
            }
        case .missingSuit(let w):
            return await collect(w) { s in
                let mine = self.ais[s].chooseMissingSuit(view: g.view(for: s))
                if case .missingSuit(let k)? = await self.ask(s, .missingSuit(suggested: mine), self.pace.choose), let e = try? g.submit(.missingSuit(k), seat: s) { return e }
                return (try? g.submit(.missingSuit(mine), seat: s)) ?? []
            }
        case .turn(let o):
            let s = o.seat
            if g.players[s].ready, !o.canSelfWin, o.kongKinds.isEmpty, let d = o.drawnTile {       // 报了听，摸什么打什么
                await pause(pace.react)
                return (try? g.submit(.discard(d), seat: s)) ?? []
            }
            if isHuman(s) {
                let lens = SeatLens(seat: s, mask: mask, rules: rules), miss = g.players[s].missingSuit
                let clear = miss.flatMap { m in g.players[s].hand.contains { $0.kind.suit == m } ? m : nil }
                for _ in 0..<3 {
                    guard let d = await ask(s, .turn(lens.options(o), mustClearSuit: clear), pace.turn ?? Double(rules.turnTime)) else { break }
                    if let e = try? g.submit(d, seat: s) { return e }
                    players[s]?.send(.error("现在不能这样打"))
                }
            } else { await pause(pace.think) }
            if Task.isCancelled { return [] }
            let ai = ais[s], v = g.view(for: s)
            let d = await Task.detached { ai.chooseTurn(view: v, options: o) }.value
            if let e = try? g.submit(d, seat: s) { return e }
            guard let t = g.players[s].hand.first(where: { o.discardable.contains($0.id) }) else { return [] }
            return (try? g.submit(.discard(t), seat: s)) ?? []
        case .claim(let w):
            return await collect(w.waiting) { s in
                let opts = w.options[s] ?? []
                if self.isHuman(s) {
                    if let d = await self.ask(s, .claim(tile: SeatLens(seat: s, mask: self.mask, rules: self.rules).open(w.tile), options: opts), self.pace.claim), let e = try? g.submit(d, seat: s) { return e }
                    // 超时没反应：能胡就替他胡，别的都算过
                    return (try? g.submit(opts.contains(.win) ? .claim(.win) : .pass, seat: s)) ?? []
                }
                await self.pause(self.pace.react)
                return (try? g.submit(self.ais[s].chooseClaim(view: g.view(for: s), tile: w.tile, options: opts), seat: s)) ?? []
            }
        case .handOver, .idle: return []
        }
    }
    /// 几个人同时做决定；最后一个人交上来时引擎才出结果。
    private func collect(_ seats: Set<Int>, _ body: @escaping @MainActor (Int) async -> [GameEvent]) async -> [GameEvent] {
        let jobs = seats.sorted().map { s in Task { @MainActor in await body(s) } }
        var out: [GameEvent] = []
        for j in jobs { out += await j.value }
        return out
    }
}

/// 所有房间和排队的人。
@MainActor
public final class Hub {
    public private(set) var rooms: [String: Room] = [:]
    private var players: [String: Player] = [:]
    private struct Waiting { let player: Player; let rules: RuleSet; let since: Date }
    private var queue: [Waiting] = []
    private let pace: Pace
    private let matchWait: Double
    public var log: (String) -> Void = { _ in }

    public init(pace: Pace = Pace(), matchWait: Double = 15) { self.pace = pace; self.matchWait = matchWait }

    /// 只认玩法、抓马和几个开关，别的规则字段一律用预设，客户端改不了规则。
    static func clean(_ r: RuleSet) -> RuleSet { RuleSet.sanitized(r) }

    /// 新连接的第一条消息必须是 hello。
    public func hello(name: String, voice: String, token: String?, version: Int, link: @escaping (ServerMessage) -> Void) -> Player? {
        guard version == netVersion else { link(.error("版本不一样，请更新游戏")); return nil }
        let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8))
        if let t = token, let p = players[t] {
            p.plug(link)
            p.name = n.isEmpty ? p.name : n
            p.voice = voice
            link(.welcome(token: t, version: netVersion))
            p.room?.returned(p)
            log("\(p.name) 回来了")
            return p
        }
        let p = Player(token: UUID().uuidString, name: n.isEmpty ? "牌友" : n, voice: String(voice.prefix(16)))
        p.plug(link)
        players[p.token] = p
        link(.welcome(token: p.token, version: netVersion))
        log("\(p.name) 上线，在线 \(players.values.filter(\.online).count) 人")
        return p
    }
    /// epoch：是哪一次连接断的。手机重连往往比旧连接断开来得早，旧的那次不算数。
    public func gone(_ p: Player, epoch: Int? = nil) {
        if let epoch, epoch != p.epoch { return }
        p.link = nil
        queue.removeAll { $0.player === p }
        p.room?.dropped(p)
        log("\(p.name) 掉线")
        let t = p.token
        Task { try? await Task.sleep(for: .seconds(600)); if let x = self.players[t], !x.online, x.room == nil { self.players[t] = nil } }
    }
    public func receive(_ m: ClientMessage, from p: Player) {
        switch m {
        case .hello: break
        case .ping(let n): p.send(.pong(n))
        case .look(let l) where p.room == nil: p.modern = true; if l.count <= 40, l.utf8.allSatisfy({ $0 < 128 }) { p.look = l }
        case .look: p.modern = true; p.room?.handle(m, from: p)
        case .create(let r, let wash):
            p.room?.leave(p)
            queue.removeAll { $0.player === p }
            open(Self.clean(r), wash).join(p)
        case .join(let code):
            queue.removeAll { $0.player === p }
            guard let r = rooms[code] else { p.send(.error("没有这个房间，检查一下房号")); return }
            if r === p.room { r.announce(); return }
            p.room?.leave(p)
            if !r.join(p) { p.send(.error(r.playing ? "这桌已经开打了" : "这桌坐满了")) }
        case .match(let r):
            p.room?.leave(p)
            queue.removeAll { $0.player === p }
            queue.append(Waiting(player: p, rules: Self.clean(r), since: Date()))
            tryMatch(r.variant)
            Task { try? await Task.sleep(for: .seconds(self.matchWait)); self.tryMatch(r.variant) }
        case .leave:
            queue.removeAll { $0.player === p }
            p.room?.leave(p)
            p.send(.left(reason: ""))
        default: p.room?.handle(m, from: p)
        }
    }
    private func open(_ r: RuleSet, _ wash: Bool) -> Room {
        var code = ""
        repeat { code = String(Int.random(in: 100_000...999_999)) } while rooms[code] != nil
        let room = Room(code: code, rules: r, handWash: wash, pace: pace)
        rooms[code] = room
        room.onEmpty = { [weak self] in self?.rooms[code] = nil; self?.log("房间 \(code) 关闭") }
        log("开房 \(code) \(r.name)")
        return room
    }
    /// 同一种玩法凑够四个人马上开；等久了用电脑补位。
    private func tryMatch(_ v: VariantID) {
        queue.removeAll { !$0.player.online }
        let same = queue.filter { $0.rules.variant == v }
        guard let first = same.first else { return }
        let waited = Date().timeIntervalSince(first.since)
        if same.count >= 4 || waited >= matchWait - 0.05 {
            let pick = Array(same.prefix(4))
            queue.removeAll { w in pick.contains { $0.player === w.player } }
            let room = open(RuleSet.preset(v), false)
            for w in pick { room.join(w.player) }
            room.begin()
        } else {
            for w in same { w.player.send(.matching(waiting: same.count, seconds: max(1, Int(matchWait - waited)))) }
        }
    }
}
