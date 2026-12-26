import XCTest
import MahjongCore
@testable import RoomKit

/// 假客户端：只用服务器发来的消息打牌，顺便检查有没有泄露别人的牌。
@MainActor
final class FakeClient {
    let hub: Hub
    var player: Player?
    var room: RoomInfo?
    var hand: [Tile] = [], hands = 0, leaks: [String] = [], errors: [String] = [], snapshots = 0, asked = 0, sum: Int?, token: String?
    var silent = false, noNext = false
    var over: MatchLog?, why = "", ballots: [Ballot] = [], results: [Bool] = [], voids = 0, chats: [String] = [], starts = 0, scores: [Int] = [], agree: Bool?
    var public_: Set<Int> = []
    init(_ hub: Hub, _ name: String) { self.hub = hub; connect(name) }
    func connect(_ name: String, token: String? = nil) { player = hub.hello(name: name, voice: "", token: token, version: netVersion) { [weak self] m in Task { @MainActor in self?.take(NetCoder.decode(ServerMessage.self, NetCoder.encode(m))!) } }; send(.look("L:f03:mmmmmmmmmmm")) }
    func send(_ m: ClientMessage) { if let p = player { hub.receive(NetCoder.decode(ClientMessage.self, NetCoder.encode(m))!, from: p) } }
    func take(_ m: ServerMessage) {
        switch m {
        case .welcome(let t, _): token = t
        case .room(let r): room = r
        case .error(let e): errors.append(e)
        case .snapshot(let s, _, _):
            snapshots += 1
            hand = s.seats[0].hand + (s.seats[0].drawn.map { [$0] } ?? [])
            for (k, x) in s.seats.enumerated() where k != 0 { if (x.hand + (x.drawn.map { [$0] } ?? [])).contains(where: { !$0.kind.isHidden }) { leaks.append("快照泄露") } }
            if s.start.wallTiles.contains(where: { !$0.kind.isHidden }) { leaks.append("快照牌墙泄露") }
        case .batch(let b):
            for e in b.events { see(e) }
            sum = b.scores.reduce(0, +); scores = b.scores
            if !silent { send(.seen(seq: b.seq)) }
        case .matchOver(let l, let r): over = l; why = r
        case .ballot(let b): ballots.append(b); if b.votes[0] == nil, let a = agree { send(.vote(id: b.id, yes: a)) }
        case .ballotOver(_, let p, _): results.append(p)
        case .voided: voids += 1
        case .chat(_, let t): chats.append(t)
        case .ask(let id, let q, _):
            asked += 1
            if silent { return }
            switch q {
            case .exchange:
                let g = Dictionary(grouping: hand, by: \.kind.suit).filter { $0.key.isNumbered && $0.value.count >= 3 }.values.first!
                send(.decide(turn: id, .exchange(Array(g.prefix(3)))))
            case .missingSuit(let s): send(.decide(turn: id, .missingSuit(s)))
            case .turn(let o, _):
                if !o.discardable.isSubset(of: Set(hand.map(\.id))) { errors.append("能打的牌不在我手里") }
                if o.canSelfWin { send(.decide(turn: id, .selfWin)) }
                else if let t = hand.first(where: { o.readyDiscards.contains($0.id) }) { send(.decide(turn: id, .ready(t))) }
                else if let k = o.kongKinds.first { send(.decide(turn: id, .kong(k))) }
                else { send(.decide(turn: id, .discard(hand.filter { o.discardable.contains($0.id) }.randomElement()!))) }
            case .claim(_, let opts): send(.decide(turn: id, opts.contains(.win) ? .claim(.win) : Bool.random() ? .claim(opts.randomElement()!) : .pass))
            }
        default: break
        }
    }
    private func see(_ e: GameEvent) {
        func secret(_ t: [Tile], _ w: String) { if t.contains(where: { !$0.kind.isHidden }) { leaks.append(w) } }
        switch e {
        case .handStarted(let i): secret(i.wallTiles, "牌墙泄露"); hand = []; starts += 1
        case .dealt(let s, let t): if s == 0 { hand += t } else { secret(t, "发牌泄露") }
        case .drew(let s, let t, _): if s == 0 { hand.append(t) } else { secret([t], "摸牌泄露") }
        case .flowerRevealed(let s, let t), .discarded(let s, let t), .loneKong(let s, let t): if s == 0 { hand.removeAll { $0.id == t.id } }; if t.kind.isHidden { leaks.append("该亮的没亮") }
        case .claimed(let s, _, let m, _), .kongDeclared(let s, let m):
            if s == 0 { hand.removeAll { t in m.tiles.contains { $0.id == t.id } } } else if m.isConcealed { if room?.rules.showsConcealedKong == true { if m.tiles.filter({ !$0.kind.isHidden }).count != 1 { leaks.append("暗杠该亮一张") } } else { secret(m.tiles, "暗杠泄露") } }
        case .won(let r) where r.seat != 0 && room?.rules.quietWins == true: secret(r.concealed.filter { $0.id != r.tile.id }, "血战胡牌泄露")
        case .exchanged(let off, let g):
            for (s, t) in g where s != 0 && (s + off) % 4 != 0 { secret(t, "换牌泄露") }
            hand.removeAll { t in g[0]!.contains { $0.id == t.id } }
            hand += g[(4 - off) % 4]!
        case .treasureSet(let s, let k): if s != 0 && !k.isHidden { leaks.append("宝牌泄露") }
        case .handEnded(let r):
            hands += 1
            if !r.isExhaustiveDraw { let ok = Set(r.wins.map(\.seat) + [0]).union(room?.rules.seatsToShow(draw: false, tenpai: []) ?? []); for (s, h) in r.finalHands.enumerated() where !ok.contains(s) { secret(h, "局末泄露") } }
            if !noNext { send(.nextHand) }
        default: break
        }
    }
}

@MainActor
final class RoomTests: XCTestCase {
    /// 条件一满足就往下走；上限放宽 6 倍，机器忙的时候不误报。
    func wait(_ t: Double, _ ok: @escaping @MainActor () -> Bool) async { let end = Date().addingTimeInterval(t * 6); while !ok(), Date() < end { try? await Task.sleep(for: .milliseconds(5)) } }

    /// 四个真人 / 两真两电脑，把每种玩法都打几局：不卡死、不泄露、分数守恒。
    private func table(_ v: VariantID, humans: Int, hands: Int) async {
        let hub = Hub(pace: .instant), cs = (0..<humans).map { FakeClient(hub, "玩家\($0)") }
        cs[0].send(.create(rules: .preset(v), handWash: false))
        await wait(2) { cs[0].room != nil }
        for c in cs.dropFirst() { c.send(.join(code: cs[0].room!.code)) }
        await wait(2) { cs[0].room!.seats.filter { !$0.empty }.count == humans }
        cs[0].send(.start)
        await wait(50) { cs.allSatisfy { $0.hands >= hands } }
        for c in cs {
            XCTAssertGreaterThanOrEqual(c.hands, hands, "\(v) 卡住了"); XCTAssertEqual(c.leaks, [], "\(v)"); XCTAssertEqual(c.errors, [], "\(v)"); XCTAssertGreaterThan(c.asked, 0)
            if v != .riichi { XCTAssertEqual(c.sum, RuleSet.preset(v).startingScore * 4) }
        }
    }
    func testVariantsA() async { for v in VariantID.allCases.prefix(6) { await table(v, humans: 4, hands: 2) } }
    func testVariantsB() async { for v in VariantID.allCases.dropFirst(6).prefix(5) { await table(v, humans: 2, hands: 2) } }
    func testVariantsC() async { for v in VariantID.allCases.dropFirst(11) { await table(v, humans: 3, hands: 2) } }

    func testReconnectAndLeave() async {
        let hub = Hub(pace: .instant), a = FakeClient(hub, "甲"), b = FakeClient(hub, "乙")
        a.send(.create(rules: .preset(.hongzhong112), handWash: false)); await wait(2) { a.room != nil }
        b.send(.join(code: a.room!.code)); await wait(2) { a.room!.seats.filter { !$0.empty }.count == 2 }
        a.send(.start); await wait(5) { b.asked > 1 }
        hub.gone(b.player!)                                            // 乙掉线，电脑代打
        let h = a.hands; await wait(20) { a.hands > h }
        XCTAssertGreaterThan(a.hands, h, "有人掉线后牌局停了")
        b.connect("乙", token: b.token); await wait(3) { b.snapshots == 1 }
        XCTAssertEqual(b.snapshots, 1); let asked = b.asked; await wait(20) { b.asked > asked + 2 }
        XCTAssertGreaterThan(b.asked, asked, "重连后轮不到他"); XCTAssertEqual(b.leaks, []); XCTAssertEqual(b.errors, [])
        a.send(.leave); await wait(5) { b.over != nil && b.room?.playing == false }
        XCTAssertEqual(b.why, "甲 离开了，牌局结束"); XCTAssertTrue(b.room!.iAmHost); XCTAssertFalse(b.room!.playing)
        XCTAssertEqual(b.over!.totals.reduce(0, +), 0); XCTAssertGreaterThan(b.over!.hands.count, 0)
        b.send(.start); let n = b.starts; await wait(10) { b.starts > n }; XCTAssertGreaterThan(b.starts, n, "散场后同一间房开不了下一场")
        b.send(.leave); await wait(2) { hub.rooms.isEmpty }; XCTAssertTrue(hub.rooms.isEmpty, "人走光了房间没关")
    }
    private func pair(_ rules: RuleSet, _ pace: Pace = .instant) async -> (Hub, FakeClient, FakeClient) {
        let hub = Hub(pace: pace), a = FakeClient(hub, "甲"), b = FakeClient(hub, "甲")
        a.send(.create(rules: rules, handWash: false)); await wait(2) { a.room != nil }
        b.send(.join(code: a.room!.code)); await wait(2) { a.room!.seats.filter { !$0.empty }.count == 2 }
        return (hub, a, b)
    }
    /// 重连比旧连接断开来得早：旧的那次断开不能把新连接带走。
    func testStaleDisconnect() async {
        let (hub, a, b) = await pair(.preset(.hongzhong112))
        XCTAssertEqual(Set(a.room!.seats.filter { !$0.empty }.map(\.name)), ["甲", "甲2"]); XCTAssertNotEqual(a.room!.mySeat, b.room!.mySeat)
        b.send(.rename(name: "粉姐", voice: "ajie")); await wait(2) { b.room!.seats[0].name == "粉姐" }; XCTAssertEqual(b.room!.seats[0].name, "粉姐"); XCTAssertEqual(b.room!.seats[0].voice, "ajie")
        b.send(.rename(name: "甲", voice: "ajie")); await wait(2) { b.room!.seats[0].name == "甲2" }; XCTAssertEqual(b.room!.seats[0].name, "甲2")
        a.send(.start); await wait(5) { b.asked > 1 }
        let old = b.player!.epoch
        b.connect("甲2", token: b.token); hub.gone(b.player!, epoch: old)
        XCTAssertTrue(b.player!.online); let n = b.asked; await wait(10) { b.asked > n + 2 }
        XCTAssertGreaterThan(b.asked, n + 2, "重连后收不到消息")
    }
    /// 等人的时候信号闪一下，位子还在；太久不回来才让出来。
    func testWaitingRoomKeepsSeat() async {
        let (hub, a, b) = await pair(.preset(.hongzhong112))
        hub.gone(b.player!); await wait(1) { a.room!.seats.contains { !$0.empty && !$0.online } }
        XCTAssertEqual(a.room!.seats.filter { !$0.empty }.count, 2)
        b.connect("甲2", token: b.token); try? await Task.sleep(for: .seconds(0.5)); XCTAssertEqual(a.room!.seats.filter { !$0.empty }.count, 2)
        hub.gone(b.player!); await wait(2) { a.room!.seats.filter { !$0.empty }.count == 1 }; XCTAssertEqual(a.room!.seats.filter { !$0.empty }.count, 1)
        // 开错房：直接再开一间，旧的关掉
        let first = a.room!.code; a.send(.create(rules: .preset(.guangdong100), handWash: true)); await wait(1) { a.room!.code != first }
        XCTAssertNil(hub.rooms[first]); XCTAssertNotNil(hub.rooms[a.room!.code]); XCTAssertTrue(a.room!.iAmHost)
        var r = RuleSet.preset(.guangdong100); r.rounds = 4; r.turnSeconds = 15; a.send(.retune(rules: r, handWash: false)); await wait(1) { a.room!.rules.rounds == 4 }
        XCTAssertEqual(a.room!.rules.turnTime, 15); XCTAssertFalse(a.room!.handWash)
    }
    func testRedealNeedsEveryone() async {
        var p = Pace.instant; p.think = 0.02...0.04; p.react = 0.01...0.02
        let (_, a, b) = await pair(.preset(.sichuanBloodBattle), p)
        b.agree = false; a.send(.start); await wait(5) { a.asked > 2 }
        a.send(.propose(.redeal)); await wait(2) { a.results.count == 1 }; XCTAssertEqual(a.results, [false]); XCTAssertEqual(a.voids, 0)
        a.send(.propose(.redeal)); await wait(1) { a.errors.count == 1 }; XCTAssertEqual(a.errors.count, 1); a.errors = []
        b.agree = nil; a.agree = true
        let n = a.starts, at = a.scores.reduce(0, +)
        b.send(.propose(.redeal)); await wait(5) { a.voids == 1 && a.starts > n }
        XCTAssertEqual(a.results.last, true); XCTAssertEqual(a.voids, 1); XCTAssertEqual(b.voids, 1); XCTAssertEqual(at, 0)
        let h = a.hands; await wait(30) { a.hands > h }; XCTAssertGreaterThan(a.hands, h, "重洗以后卡住了"); XCTAssertEqual(a.leaks + b.leaks, []); XCTAssertEqual(a.errors + b.errors, [])
        a.send(.chat("  快点\n啊 ")); await wait(1) { !b.chats.isEmpty }; XCTAssertEqual(b.chats, ["快点啊"])
    }
    func testRoundsAndExtend() async {
        var r = RuleSet.preset(.hongzhong112); r.rounds = 2
        let (_, a, b) = await pair(r)
        a.noNext = true; b.noNext = true; b.agree = true
        a.send(.start); await wait(30) { a.hands == 1 }; await wait(30) { a.hands == 2 }
        a.send(.propose(.extend(1))); await wait(3) { a.room!.rules.rounds == 3 }; XCTAssertEqual(a.room!.rules.rounds, 3)
        await wait(30) { a.over != nil }
        XCTAssertEqual(a.over?.hands.count, 3); XCTAssertEqual(a.why, "3 局打完了"); XCTAssertEqual(a.over!.totals, a.scores); XCTAssertEqual(b.over!.totals, b.scores)
        XCTAssertEqual(a.over!.tallies.map(\.wins).reduce(0, +), a.over!.hands.flatMap(\.wins).count)
        for s in 0..<4 { let t = a.over!.tallies[s]; XCTAssertEqual(t.byWin + t.byKong + t.byOther, a.over!.totals[s]) }
    }
    func testSilentPlayerGetsAuto() async {
        var p = Pace.instant; p.turn = 0.2; p.claim = 0.1; p.seen = 0.1; p.opening = 0.1
        let hub = Hub(pace: p), a = FakeClient(hub, "甲"), b = FakeClient(hub, "挂机"); b.silent = true
        a.send(.create(rules: .preset(.guangdong100), handWash: false)); await wait(2) { a.room != nil }
        b.send(.join(code: a.room!.code)); await wait(1) { a.room!.seats.filter { !$0.empty }.count == 2 }
        a.send(.start); await wait(30) { a.hands >= 1 }
        XCTAssertGreaterThanOrEqual(a.hands, 1); XCTAssertTrue(a.room!.seats.contains { $0.auto })
    }
    func testMatchmakingAndErrors() async {
        let hub = Hub(pace: .instant, matchWait: 0.4), cs = (0..<2).map { FakeClient(hub, "配\($0)") }
        for c in cs { c.send(.match(rules: .preset(.guangdong100))) }
        await wait(3) { cs.allSatisfy { $0.room?.playing == true } }
        XCTAssertEqual(cs[0].room?.code, cs[1].room?.code); XCTAssertEqual(cs[0].room?.seats.filter(\.isBot).count, 2)
        let x = FakeClient(hub, "丙"); x.send(.join(code: "000000")); await wait(1) { !x.errors.isEmpty }; XCTAssertEqual(x.errors.count, 1)
        x.send(.join(code: cs[0].room!.code)); await wait(1) { x.errors.count == 2 }; XCTAssertEqual(x.errors.last, "这桌已经开打了")
        XCTAssertNil(hub.hello(name: "旧", voice: "", token: nil, version: 0) { _ in })
        var cheat = RuleSet.preset(.sichuanBloodBattle); cheat.baseScore = 999_999; cheat.minFan = -5; cheat.handSize = 3
        let c = Hub.clean(cheat); XCTAssertEqual(c.handSize, 13); XCTAssertEqual(c.baseScore, 1)
    }
}
