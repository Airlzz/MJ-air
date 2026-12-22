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
    var silent = false
    var public_: Set<Int> = []
    init(_ hub: Hub, _ name: String) { self.hub = hub; connect(name) }
    func connect(_ name: String, token: String? = nil) { player = hub.hello(name: name, voice: "", token: token, version: netVersion) { [weak self] m in Task { @MainActor in self?.take(NetCoder.decode(ServerMessage.self, NetCoder.encode(m))!) } } }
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
            sum = b.scores.reduce(0, +)
            if !silent { send(.seen(seq: b.seq)) }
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
        case .handStarted(let i): secret(i.wallTiles, "牌墙泄露"); hand = []
        case .dealt(let s, let t): if s == 0 { hand += t } else { secret(t, "发牌泄露") }
        case .drew(let s, let t, _): if s == 0 { hand.append(t) } else { secret([t], "摸牌泄露") }
        case .flowerRevealed(let s, let t), .discarded(let s, let t), .loneKong(let s, let t): if s == 0 { hand.removeAll { $0.id == t.id } }; if t.kind.isHidden { leaks.append("该亮的没亮") }
        case .claimed(let s, _, let m, _), .kongDeclared(let s, let m):
            if s == 0 { hand.removeAll { t in m.tiles.contains { $0.id == t.id } } } else if m.isConcealed { secret(m.tiles, "暗杠泄露") }
        case .exchanged(let off, let g):
            for (s, t) in g where s != 0 && (s + off) % 4 != 0 { secret(t, "换牌泄露") }
            hand.removeAll { t in g[0]!.contains { $0.id == t.id } }
            hand += g[(4 - off) % 4]!
        case .treasureSet(let s, let k): if s != 0 && !k.isHidden { leaks.append("宝牌泄露") }
        case .handEnded(let r):
            hands += 1
            if !r.isExhaustiveDraw { let ok = Set(r.wins.map(\.seat) + [0]); for (s, h) in r.finalHands.enumerated() where !ok.contains(s) { secret(h, "局末泄露") } }
            send(.nextHand)
        default: break
        }
    }
}

@MainActor
final class RoomTests: XCTestCase {
    func wait(_ t: Double, _ ok: @escaping @MainActor () -> Bool) async { let end = Date().addingTimeInterval(t); while !ok(), Date() < end { try? await Task.sleep(for: .milliseconds(5)) } }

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
        a.send(.leave); let k = b.hands; await wait(20) { b.hands > k }
        XCTAssertGreaterThan(b.hands, k, "房主走了牌局停了"); XCTAssertTrue(b.room!.iAmHost)
        b.send(.leave); await wait(2) { hub.rooms.isEmpty }; XCTAssertTrue(hub.rooms.isEmpty, "人走光了房间没关")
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
        let c = Hub.clean(cheat); XCTAssertEqual(c.handSize, 13); XCTAssertLessThanOrEqual(c.baseScore, 100)
    }
}
