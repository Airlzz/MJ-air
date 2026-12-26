import XCTest
@testable import MahjongCore

/// 用手算过的牌例核对新玩法的番和分。
final class LocalRulesTests: XCTestCase {
    /// 最后一张是胡的牌。z：1-4 东南西北，5 中 6 发 7 白
    func ev(_ v: VariantID, _ hand: String, _ self_: Bool = false, melds: [Meld] = [], _ set: (inout WinContext) -> Void = { _ in }) -> WinEvaluation? {
        let k = TileKind.parse(hand)
        var c = WinContext(rules: .preset(v), concealed: k, melds: melds, winningTile: k.last!, selfDraw: self_)
        c.seatWind = .south; c.roundWind = .east; c.ready = v == .shanghai || v == .dongbei
        c.wildKind = RuleSet.preset(v).effectiveWildcard(flipped: nil)
        set(&c)
        return Scorer.evaluate(c)
    }
    func names(_ e: WinEvaluation?) -> Set<String> { Set(e?.items.map(\.name) ?? []) }
    func meld(_ kind: MeldKind, _ s: String) -> Meld {
        let t = TileKind.parse(s).enumerated().map { Tile(id: 1000 + $0.element.index * 10 + $0.offset, kind: $0.element) }
        return Meld(kind: kind, tiles: t, claimed: kind == .kong(.concealed) ? nil : t[0], fromSeat: kind == .kong(.concealed) ? nil : 1)
    }

    // 日麻：点数表上的标准例子
    func testRiichiPoints() {
        // 立直平和断幺 荣和 30 符 3 番：子家 3900
        var e = ev(.riichi, "234m456m34588s67p5p") { $0.ready = true }
        XCTAssertEqual(e?.totalFan, 3); XCTAssertEqual(e?.fu, 30); XCTAssertEqual(e?.pointsPerPayer, 3900)
        // 平和自摸 20 符 2 番
        e = ev(.riichi, "123m456m34599s67p5p", true)
        XCTAssertEqual(names(e), ["平和", "门前清自摸和"]); XCTAssertEqual(e?.fu, 20)
        // 七对子 25 符 2 番 = 1600
        e = ev(.riichi, "1133m5577p2299s4z4z")
        XCTAssertEqual(e?.fu, 25); XCTAssertEqual(e?.pointsPerPayer, 1600)
        // 没有役不能和（副露、非役牌）
        XCTAssertNil(ev(.riichi, "23499m678p55s5s", melds: [meld(.chi, "123s")]))
        // 只有宝牌也不能和
        XCTAssertNil(ev(.riichi, "23499m678p55s5s", melds: [meld(.chi, "123s")]) { $0.dora = [TileKind(.wan, 8)] })
        // 副露役牌中 + 宝牌 2 = 3 番
        e = ev(.riichi, "23499m678p55s5s", melds: [meld(.pong, "555z")]) { $0.dora = [TileKind(.wan, 8)] }
        XCTAssertEqual(e?.totalFan, 3)
        // 役满
        XCTAssertEqual(ev(.riichi, "19m19p19s12345677z")?.pointsPerPayer, 32000)
        XCTAssertTrue(names(ev(.riichi, "111m333p555s77799m", true)).contains("四暗刻"))
        // 双碰荣和只能算三暗刻
        XCTAssertTrue(names(ev(.riichi, "111m333p555s7799m7m")).isSuperset(of: ["三暗刻", "对对和"]))
        // 一杯口、三色、一气
        XCTAssertTrue(names(ev(.riichi, "223344m567p5588s5s")).contains("一杯口"))
        XCTAssertTrue(names(ev(.riichi, "234m234p23455s78s6s")).contains("三色同顺"))
        XCTAssertTrue(names(ev(.riichi, "123456789m55s78p9p")).contains("一气通贯"))
        // 二杯口不当七对子算
        XCTAssertTrue(names(ev(.riichi, "223344m556677p8s8s")).contains("二杯口"))
        XCTAssertEqual(Riichi.dora(after: .white), .green); XCTAssertEqual(Riichi.dora(after: .red), .white)
        XCTAssertEqual(Riichi.dora(after: .north), .east); XCTAssertEqual(Riichi.dora(after: TileKind(.wan, 9)), TileKind(.wan, 1))
    }

    func testShanghai() {
        // 没敲不能胡
        XCTAssertNotNil(ev(.shanghai, "123m456p789s22p34s5s"))
        // 混一色碰碰胡：2 番（门前清再 1 番），2 朵花 + 风刻 1 花 → (1+3)×2^3 = 32 → 勒子 20
        let e = ev(.shanghai, "111m333m555m1112z2z") { $0.flowers = [TileKind(.flower, 1), .red] }
        XCTAssertTrue(names(e).isSuperset(of: ["混一色", "碰碰胡", "门前清", "3 花"])); XCTAssertEqual(e?.pointsPerPayer, 20)
        XCTAssertEqual(ev(.shanghai, "456p789s22p34s5s", melds: [meld(.chi, "123m")]) { $0.flowers = [.red] }?.pointsPerPayer, 2)
    }

    func testWuhan() {
        let lai = TileKind(.wan, 9)
        let open = [meld(.pong, "333p")]
        XCTAssertNil(ev(.wuhan, "123m456p789s22p34s5s") { $0.wildKind = lai }, "没开口不能胡")
        XCTAssertNil(ev(.wuhan, "123m789s44p34s5s", melds: open) { $0.wildKind = lai }, "小胡将要二五八")
        XCTAssertNil(ev(.wuhan, "123m22p34s55z5s", melds: open) { $0.wildKind = lai }, "手里有红中不能胡")
        let e = ev(.wuhan, "123m789s22p34s5s", melds: open) { $0.wildKind = lai; $0.loneKongs = [.red, lai] }
        XCTAssertEqual(names(e), ["屁胡", "硬胡", "红中杠 ×1", "赖子杠 ×1"]); XCTAssertEqual(e?.totalFan, 4); XCTAssertEqual(e?.pointsPerPayer, 16)
        XCTAssertNil(ev(.wuhan, "13m79s22p99m34s5s", melds: open) { $0.wildKind = lai }, "屁胡最多一张赖子")
    }

    func testChangsha() {
        XCTAssertNil(ev(.changsha, "123m456p789s33p34s5s"), "小胡要二五八将")
        XCTAssertEqual(ev(.changsha, "123m456p789s22p34s5s")?.pointsPerPayer, 1)
        XCTAssertTrue(names(ev(.changsha, "111m333p777s6699s9s")).contains("碰碰胡"), "大胡不用二五八将")
        XCTAssertTrue(names(ev(.changsha, "2258m2558p22588s8s")).contains("将将胡"), "将将胡不用成牌")
        XCTAssertEqual(ev(.changsha, "1133557799m2244m")?.totalFan, 12, "清一色 + 七小对") 
    }

    func testHangzhou() {
        // 白板财神；普通胡不是爆头
        XCTAssertEqual(names(ev(.hangzhou, "123m456p789s22p34s5s", true)), ["平胡"])
        // 四组成牌 + 财神，摸任意一张：爆头
        let e = ev(.hangzhou, "123m456p789s345s7z1z", true)
        XCTAssertEqual(names(e), ["爆头"]); XCTAssertEqual(e?.pointsPerPayer, 2)
        XCTAssertEqual(ev(.hangzhou, "123m456p789s345s7z1z", true) { $0.drift = 1 }?.pointsPerPayer, 4)
    }

    func testDongbei() {
        let open = [meld(.pong, "111m")]
        XCTAssertNil(ev(.dongbei, "111m234m456p78s22p9s"), "没开门")
        XCTAssertNil(ev(.dongbei, "234m456m78m22p3p4p9m", melds: open), "三门不齐")
        XCTAssertEqual(names(ev(.dongbei, "234m456p22p68s234s7s", melds: open)), ["夹胡"])
        XCTAssertTrue(names(ev(.dongbei, "333p555s777m22p2p", melds: open)).contains("飘胡") || ev(.dongbei, "333p555s777m2p2p", melds: open) != nil)
    }

    /// 七对不用三门齐、不用开门，但还是要先报听。
    func testDongbeiSevenPairs() {
        XCTAssertEqual(names(ev(.dongbei, "1133m5577p2299s4m4m")), ["七对"])
        XCTAssertEqual(names(ev(.dongbei, "2233m5577m4466m8m8m")), ["七对"], "一门也行，没幺九也行")
        XCTAssertEqual(names(ev(.dongbei, "3333m5577p2299s4m4m", true)), ["豪华七对", "自摸"])
        let g = MahjongGame(rules: .dongbei, seed: 3, names: ["a", "b", "c", "d"]); _ = g.startHand()
        let h = tiles("1133m5577p2299s4m4m")
        XCTAssertNil(g.evaluateWin(seat: 0, tile: h.last!, concealed: h, selfDraw: true), "没报听不能胡")
    }

    func testWuxi() {
        func fl(_ n: Int) -> [TileKind] { (0..<n).map { TileKind(.flower, $0 + 1) } }
        let plain = "123m456p789s22p34s5s"
        XCTAssertNil(ev(.wuxi, plain, true) { $0.flowers = fl(1) }, "自摸要 2 花")
        XCTAssertEqual(ev(.wuxi, plain, true) { $0.flowers = fl(2) }?.pointsPerPayer, 4, "2 花，自摸翻一番")
        XCTAssertNil(ev(.wuxi, plain) { $0.flowers = fl(2) }, "点炮要 3 花")
        XCTAssertEqual(ev(.wuxi, plain) { $0.flowers = fl(3) }?.pointsPerPayer, 3)
        // 字牌：碰 1、自己凑的刻子 2、明杠 3、暗杠 4；万条筒明杠 1、暗杠 2
        func n(_ m: Meld) -> Set<String> { names(ev(.wuxi, "456p789s22p34s5s", true, melds: [m]) { $0.flowers = fl(2) }) }
        XCTAssertTrue(n(meld(.pong, "111z")).contains("3 花")); XCTAssertTrue(n(meld(.kong(.exposed), "1111z")).contains("5 花")); XCTAssertTrue(n(meld(.kong(.concealed), "1111z")).contains("6 花"))
        XCTAssertTrue(n(meld(.kong(.added), "1111m")).contains("3 花")); XCTAssertTrue(n(meld(.kong(.concealed), "1111m")).contains("4 花")); XCTAssertTrue(n(meld(.pong, "111m")).contains("2 花"))
        XCTAssertTrue(names(ev(.wuxi, "123m456p111z22p34s5s", true)).contains("2 花"), "暗刻自己就够 2 花")
        XCTAssertNil(ev(.wuxi, "123m456p22p345s11z1z") { $0.flowers = fl(1) }, "别人打的凑成刻子只算 1 花")
        // 满贯
        XCTAssertEqual(ev(.wuxi, "123456789m55m34m5m")?.pointsPerPayer, 30); XCTAssertEqual(ev(.wuxi, "1133m5577p2299s4z4z")?.pointsPerPayer, 30)
        XCTAssertEqual(ev(.wuxi, "111m333m555m777m9m9m")?.pointsPerPayer, 60); XCTAssertEqual(ev(.wuxi, "111222333555z66z")?.pointsPerPayer, 60)
        XCTAssertEqual(ev(.wuxi, "123m456m111z22z34m5m", true) { $0.flowers = fl(8) }?.pointsPerPayer, 30, "封顶")
    }

    func testHongzhongHorses() {
        var r = RuleSet.hongzhong
        for (n, a, b) in [(4, 4, 6), (6, 6, 8), (8, 8, 10)] { r.horseCount = n; XCTAssertEqual(r.horsesToDraw(hasWild: true, dealerStreak: 0), a); XCTAssertEqual(r.horsesToDraw(hasWild: false, dealerStreak: 0), b) }
        r.streakBonus = 2; XCTAssertEqual(r.horsesToDraw(hasWild: true, dealerStreak: 3), 14)
        r.horseAllHit = true; XCTAssertEqual(r.horsesToDraw(hasWild: false, dealerStreak: 3), 1); XCTAssertEqual(RuleSet.sanitized(r).streakMode, 1)
        // 真打一把：平胡一份是 1 分；三家各付 底 1 + 中马数
        for (hand, count) in [("123m456m789m22p34s5s", 6), ("123m456m789m22p35s5z", 4)] {
            let g = started(.hongzhong, dealer: 0), h = tiles(hand)
            g.players[0].hand = h; g.dealerStreak = 0
            let w = win(g.selfWin(seat: 0, tile: h.last!))!
            XCTAssertEqual(w.horses.count, count); XCTAssertEqual(w.evaluation.pointsPerPayer, 1)
            XCTAssertEqual(w.horsePoints, w.horses.filter { $0.kind == .red || [1, 5, 9].contains($0.kind.rank) && $0.kind.isNumbered }.count)
            XCTAssertEqual(w.deltas, [3 * (1 + w.horsePoints), -1 - w.horsePoints, -1 - w.horsePoints, -1 - w.horsePoints])
        }
        for seed in 1...12 {
            var x = RuleSet.hongzhong; x.horseAllHit = true; x.horseCount = 1
            let g = MahjongGame(rules: x, seed: UInt64(seed), names: ["a", "b", "c", "d"]); _ = g.startHand()
            let h = tiles("123m456m789m22p35s5z"); g.players[1].hand = h
            let w = win(g.selfWin(seat: 1, tile: h.last!))!, k = w.horses[0].kind
            XCTAssertEqual(w.horses.count, 1); XCTAssertEqual(w.horsePoints, k.isNumbered ? k.rank : 10); XCTAssertEqual(w.deltas[0], -1 - w.horsePoints)
        }
    }

    func testStreakBonus() {
        var r = RuleSet.hongzhong; r.streakBonus = 1; r.horseCount = 0
        let h = tiles("123m456m789m22p35s5z")
        var g = MahjongGame(rules: r, seed: 5, names: ["a", "b", "c", "d"], dealer: 0); _ = g.startHand()
        g.dealerStreak = 2; g.players[0].hand = h
        XCTAssertEqual(win(g.selfWin(seat: 0, tile: h.last!))!.deltas, [9, -3, -3, -3], "庄家连两庄，三家各多付 2 分")
        g = MahjongGame(rules: r, seed: 5, names: ["a", "b", "c", "d"], dealer: 0); _ = g.startHand()
        g.dealerStreak = 2; g.players[1].hand = h
        XCTAssertEqual(win(g.selfWin(seat: 1, tile: h.last!))!.deltas, [-3, 5, -1, -1], "闲家胡，只有庄家多付")
    }

    /// 上家打的牌我能吃、下家能碰：先问下家碰不碰，不碰才问我吃。
    func testChiWaitsForPong() throws {
        for takes in [true, false] {
            let g = started(.shanghai, dealer: 0)
            let t = Tile(id: 9000, kind: TileKind(.wan, 5))
            g.players[0].hand = [t] + tiles("19p19s1234z19m147p"); g.players[1].hand = tiles("46m19p19s1234z258p", from: 9100)
            g.players[2].hand = tiles("55m19p19s1234z369p", from: 9200); g.players[3].hand = tiles("19m19p19s1234z369s", from: 9300)
            _ = g.discard(t, seat: 0)
            guard case .claim(let w) = g.pending else { return XCTFail() }
            XCTAssertEqual(w.waiting, [2], "先只问能碰的"); XCTAssertEqual(w.options[2], [.pong])
            let e = try g.submit(takes ? .claim(.pong) : .pass, seat: 2)
            if takes { guard case .turn(let o) = g.pending else { return XCTFail() }; XCTAssertEqual(o.seat, 2); continue }
            XCTAssertTrue(e.isEmpty)
            guard case .claim(let c) = g.pending else { return XCTFail("没轮到问吃") }
            XCTAssertEqual(c.waiting, [1]); XCTAssertEqual(c.options[1], [.chi(TileKind(.wan, 4))])
            _ = try g.submit(.claim(.chi(TileKind(.wan, 4))), seat: 1)
            XCTAssertEqual(g.players[1].melds.count, 1)
        }
    }

    /// 川麻联机：别人胡了只看得到胡的那张；别人的暗杠看得到一张。
    func testSichuanSecrets() {
        let g = started(.sichuan, dealer: 0), h = tiles("22m123m456m789m345m")
        g.players[1].missingSuit = .tong; g.players[1].melds = []
        let hand = Array(h.prefix(14)); g.players[1].hand = hand
        let w = win(g.selfWin(seat: 1, tile: hand.last!))!, mask = Array(0..<20000)
        func see(_ s: Int) -> WinRecord { if case .won(let r) = SeatLens(seat: s, mask: mask, rules: g.rules).event(.won(w)) { return r }; fatalError() }
        XCTAssertEqual(see(0).concealed.filter { !$0.kind.isHidden }.map(\.id), [w.tile.id]); XCTAssertEqual(see(0).evaluation.shape, .standard(Decomposition(pair: w.tile.kind, sets: [])))
        XCTAssertFalse(see(1).concealed.contains { $0.kind.isHidden })
        let k = GameEvent.kongDeclared(seat: 1, meld: meld(.kong(.concealed), "1111m"))
        if case .kongDeclared(_, let m) = SeatLens(seat: 0, mask: mask, rules: .sichuan).event(k) { XCTAssertEqual(m.tiles.filter { !$0.kind.isHidden }.count, 1) }
        if case .kongDeclared(_, let m) = SeatLens(seat: 0, mask: mask, rules: .taiwan).event(k) { XCTAssertTrue(m.tiles.allSatisfy(\.kind.isHidden)) }
    }

    func testStartsFromZero() {
        for v in VariantID.allCases { let r = RuleSet.preset(v); XCTAssertEqual(r.startingScore, 0); XCTAssertEqual(r.baseScore, 1); XCTAssertEqual(RuleSet.sanitized(r), r, "\(v)") }
        var old = RuleSet.hongzhong; old.startingScore = 5000; old.baseScore = 50; old.horseCount = 2
        XCTAssertEqual(RuleSet.sanitized(old), .hongzhong)
    }

    func tiles(_ s: String, from: Int = 8000) -> [Tile] { TileKind.parse(s).enumerated().map { Tile(id: from + $0.offset, kind: $0.element) } }
    func started(_ r: RuleSet, dealer: Int) -> MahjongGame { let g = MahjongGame(rules: r, seed: 5, names: ["a", "b", "c", "d"], dealer: dealer); _ = g.startHand(); return g }
    func win(_ e: [GameEvent]) -> WinRecord? { for case .won(let w) in e { return w }; return nil }

    func testFuzhou() {
        let gold = TileKind(.tong, 5)
        // 三金倒：牌型不成也能胡
        let e = ev(.fuzhou, "13579m1357s55p2468p25m5p", true) { $0.wildKind = gold; $0.flowers = [.red, .east] }
        XCTAssertTrue(names(e).contains("三金倒")); XCTAssertEqual(e?.pointsPerPayer, (5 + 2 + 3) * 2 + 40)
        // 平胡 2 花
        XCTAssertEqual(ev(.fuzhou, "123m456m789m123s456s7s7s") { $0.wildKind = gold; $0.flowers = [.red, .east] }?.pointsPerPayer, (5 + 2) * 2)
    }

    func testGuiyang() {
        XCTAssertNil(ev(.guiyang, "123m456p789s22p34s5s", true), "要缺一门")
        XCTAssertNil(ev(.guiyang, "123m456m789m22p34p5p"), "平胡点炮要有杠")
        XCTAssertEqual(ev(.guiyang, "123m456m789m22p34p5p", true)?.pointsPerPayer, 2)
        XCTAssertNotNil(ev(.guiyang, "456m789m22p34p5p", melds: [meld(.kong(.exposed), "1111m")]))
        XCTAssertEqual(ev(.guiyang, "1133557799m2244m")?.pointsPerPayer, 20)
    }

    /// 开局时从牌墙拿走的每一张，都要有事件告诉桌面，不然画面上那张牌还留在牌墙里（福州开金翻到花就漏过）。
    func testEveryTakenTileIsAnnounced() {
        for v in VariantID.allCases {
            for seed in 0..<60 {
                let g = MahjongGame(rules: .preset(v), seed: UInt64(seed), names: ["a", "b", "c", "d"], dealer: 0)
                var told = Set<Int>()
                for e in g.startHand() {
                    switch e {
                    case .dealt(_, let t): told.formUnion(t.map(\.id))
                    case .drew(_, let t, _): told.insert(t.id)
                    case .indicatorRevealed(let k, let t, _) where k != .dora: told.insert(t.id)
                    default: break
                    }
                }
                let taken = Set(g.wall.tiles.indices.filter { g.wall.taken[$0] }.map { g.wall.tiles[$0].id })
                XCTAssertEqual(told, taken, "\(v) 种子 \(seed)")
            }
        }
    }
}
