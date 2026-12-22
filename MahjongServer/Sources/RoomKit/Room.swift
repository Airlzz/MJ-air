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
    public var online: Bool { link != nil }
    init(token: String, name: String, voice: String) { self.token = token; self.name = name; self.voice = voice }
    func send(_ m: ServerMessage) { link?(m) }
}

/// 各种等待时间（秒）。测试时全部调短。
public struct Pace: Sendable {
    public var turn = 30.0, claim = 12.0, choose = 45.0, next = 25.0
    /// 等客户端把动画放完，最多等这么久。
    public var seen = 25.0, opening = 75.0
    public var think: ClosedRange<Double> = 0.7...2.0
    public var react: ClosedRange<Double> = 0.35...0.8
    public var abandoned = 180.0
    public init() {}
    public static var instant: Pace { var p = Pace(); p.turn = 4; p.claim = 4; p.choose = 4; p.next = 0.2; p.seen = 2; p.opening = 2; p.think = 0...0.001; p.react = 0...0.001; p.abandoned = 3; return p }
}

@MainActor
public final class Room {
    public let code: String
    public private(set) var rules: RuleSet
    let handWash: Bool
    let pace: Pace
    private(set) var players: [Player?] = [nil, nil, nil, nil]
    private var bots: [String?] = [nil, nil, nil, nil]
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

    init(code: String, rules: RuleSet, handWash: Bool, pace: Pace) {
        self.code = code; self.rules = rules; self.handWash = handWash; self.pace = pace
    }

    // MARK: 进出

    var humans: [Int] { (0..<4).filter { players[$0] != nil } }
    func seat(of p: Player) -> Int? { players.firstIndex { $0 === p } }

    @discardableResult
    func join(_ p: Player) -> Bool {
        if seat(of: p) != nil { return true }
        guard !playing, let s = [0, 2, 1, 3].first(where: { players[$0] == nil }) else { return false }
        players[s] = p
        p.room = self
        if host == nil { host = p }
        announce()
        return true
    }
    func leave(_ p: Player) {
        guard let s = seat(of: p) else { return }
        p.room = nil
        if playing { bots[s] = p.name + "（电脑）" }          // 中途走的人由电脑接着打完
        players[s] = nil
        if host === p { host = humans.first.flatMap { players[$0] } }
        answer(s, nil)
        if humans.isEmpty { close() } else { announce(); tickSeen(); tickNext() }
    }
    /// 掉线：位子留着，电脑先代打。
    func dropped(_ p: Player) {
        guard let s = seat(of: p) else { return }
        if !playing { leave(p); return }
        answer(s, nil)
        if !humans.contains(where: { players[$0]!.online }) { aloneSince = Date() }
        announce(); tickSeen(); tickNext()
    }
    /// 重连：补一份整桌状态。
    func returned(_ p: Player) {
        guard let s = seat(of: p) else { return }
        aloneSince = nil
        auto[s] = false; misses[s] = 0
        announce()
        guard playing, let g = game, let start, !mask.isEmpty else { return }
        let lens = SeatLens(seat: s, mask: mask)
        p.send(.snapshot(lens.snapshot(g, start: start), scores: lens.rotate(g.players.map(\.score)), waits: waits(s)))
        seen[s] = seq
        if case .handOver(let r) = g.pending { p.send(.batch(NetBatch(seq: seq, events: [lens.event(.handEnded(r), showHands: showing(r))], scores: lens.rotate(g.players.map(\.score)), waits: []))) }
        if let a = asks[s] { p.send(.ask(turn: a.id, a.ask, seconds: max(1, Int(a.until.timeIntervalSinceNow)))) }
        tickSeen()
    }
    func close() {
        loop?.cancel()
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
            if let p = players[k] { return RoomSeat(name: p.name, online: p.online, auto: auto[k], voice: p.voice) }
            if let b = bots[k] { return RoomSeat(name: b, isBot: true) }
            return RoomSeat(name: "", empty: true)
        }
        return RoomInfo(code: code, rules: rules, handWash: handWash, seats: (0..<4).map { all[($0 + s) % 4] }, iAmHost: host === players[s], playing: playing)
    }
    func announce() { for s in humans { players[s]!.send(.room(info(for: s))) } }

    // MARK: 客户端消息

    func handle(_ m: ClientMessage, from p: Player) {
        guard let s = seat(of: p) else { return }
        switch m {
        case .start: if host === p, !playing { begin() }
        case .decide(let turn, let d):
            guard let a = asks[s], a.id == turn, let g = game else { return }
            guard let real = SeatLens(seat: s, mask: mask).decision(d, hand: g.players[s].hand) else { p.send(.error("这张牌现在不能打")); return }
            misses[s] = 0
            answer(s, real)
        case .seen(let n): seen[s] = max(seen[s], n); tickSeen()
        case .nextHand: wantNext.insert(s); tickNext()
        case .auto(let on):
            auto[s] = on; misses[s] = 0
            if on { answer(s, nil) }
            announce()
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
        var spare = ["王叔", "李姐", "阿强"]
        for s in 0..<4 where players[s] == nil { bots[s] = spare.removeFirst() }
        game = MahjongGame(rules: rules, seed: .random(in: .min ... .max), names: (0..<4).map { players[$0]?.name ?? bots[$0]! }, dealer: Int.random(in: 0..<4))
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
            broadcast(events)
            await everyoneSeen(limit: opening ? pace.opening : pace.seen)
            if Task.isCancelled { return }
            if let t = aloneSince, Date().timeIntervalSince(t) > pace.abandoned { close(); return }
            if case .handOver = g.pending {
                handsPlayed += 1
                await everyoneReadyForNext()
                if Task.isCancelled { return }
                g.reseed(.random(in: .min ... .max))
                events = g.startNextHand()
            } else {
                events = await step(g)
            }
        }
    }

    private func showing(_ r: HandResult) -> Set<Int> {
        guard r.isExhaustiveDraw, let g = game else { return [] }
        switch rules.scoring {
        case .sichuan, .guiyang: return [0, 1, 2, 3]
        case .riichi: return Set((0..<4).filter { s in g.players[s].ready || r.notes.contains { $0.hasPrefix("听牌") && $0.contains(g.players[s].name) } })
        default: return []
        }
    }
    private func broadcast(_ events: [GameEvent]) {
        guard let g = game, !events.isEmpty else { return }
        seq += 1
        var show = Set<Int>()
        for case .handEnded(let r) in events { show = showing(r) }
        for s in humans where players[s]!.online {
            let lens = SeatLens(seat: s, mask: mask)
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
    private func everyoneSeen(limit: Double) async {
        if caughtUp { return }
        let timer = Task { try? await Task.sleep(for: .seconds(limit)); if !Task.isCancelled { self.seenWaiter?.resume(); self.seenWaiter = nil } }
        await withCheckedContinuation { seenWaiter = $0 }
        timer.cancel()
    }
    private var caughtUp: Bool { humans.allSatisfy { !players[$0]!.online || seen[$0] >= seq } }
    private func tickSeen() { if caughtUp { seenWaiter?.resume(); seenWaiter = nil } }

    private func everyoneReadyForNext() async {
        wantNext = []
        let timer = Task { try? await Task.sleep(for: .seconds(self.pace.next)); if !Task.isCancelled { self.nextWaiter?.resume(); self.nextWaiter = nil } }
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
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, self.asks[s]?.id == id else { return }
            self.misses[s] += 1
            if self.misses[s] >= 2, !self.auto[s] { self.auto[s] = true; self.announce() }        // 连着两次没反应：托管
            self.answer(s, nil)
        }
        let d = await withCheckedContinuation { c in
            asks[s] = Pending(id: id, ask: q, until: Date().addingTimeInterval(seconds), done: c)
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
                let lens = SeatLens(seat: s, mask: mask), miss = g.players[s].missingSuit
                let clear = miss.flatMap { m in g.players[s].hand.contains { $0.kind.suit == m } ? m : nil }
                for _ in 0..<3 {
                    guard let d = await ask(s, .turn(lens.options(o), mustClearSuit: clear), pace.turn) else { break }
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
                    if let d = await self.ask(s, .claim(tile: SeatLens(seat: s, mask: self.mask).open(w.tile), options: opts), self.pace.claim), let e = try? g.submit(d, seat: s) { return e }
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

    /// 只认玩法、底分、抓马，别的规则字段一律用预设，客户端改不了规则。
    static func clean(_ r: RuleSet) -> RuleSet {
        var x = RuleSet.preset(r.variant)
        x.baseScore = min(max(1, r.baseScore), x.baseScore * 10)
        if x.supportsHorses { x.horseCount = min(max(0, r.horseCount), 8); x.horseAllHit = r.horseAllHit && x.scoring != .changsha }
        return x
    }

    /// 新连接的第一条消息必须是 hello。
    public func hello(name: String, voice: String, token: String?, version: Int, link: @escaping (ServerMessage) -> Void) -> Player? {
        guard version == netVersion else { link(.error("版本不一样，请更新游戏")); return nil }
        let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8))
        if let t = token, let p = players[t] {
            p.link = link
            p.name = n.isEmpty ? p.name : n
            p.voice = voice
            link(.welcome(token: t, version: netVersion))
            p.room?.returned(p)
            log("\(p.name) 回来了")
            return p
        }
        let p = Player(token: UUID().uuidString, name: n.isEmpty ? "牌友" : n, voice: String(voice.prefix(16)))
        p.link = link
        players[p.token] = p
        link(.welcome(token: p.token, version: netVersion))
        log("\(p.name) 上线，在线 \(players.values.filter(\.online).count) 人")
        return p
    }
    public func gone(_ p: Player) {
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
