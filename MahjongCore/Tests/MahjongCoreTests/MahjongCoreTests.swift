import XCTest
@testable import MahjongCore

final class HandTests: XCTestCase {
    func counts(_ s: String) -> TileCounts { TileCounts(TileKind.parse(s)) }

    func testStandardWin() {
        XCTAssertTrue(HandAnalyzer.isStandardWin(counts("123m456m789m123p11s"), jokers: 0))
        XCTAssertTrue(HandAnalyzer.isStandardWin(counts("111222333m11p"), jokers: 0))
        XCTAssertFalse(HandAnalyzer.isStandardWin(counts("123m456m789m124p11s"), jokers: 0))
        XCTAssertTrue(HandAnalyzer.isStandardWin(counts("11z"), jokers: 0))
    }

    func testJokers() {
        // 12p 缺 3p，用一个癞子补
        XCTAssertTrue(HandAnalyzer.isStandardWin(counts("123m456m789m12p11s"), jokers: 1))
        // 单张 9m + 癞子做将
        XCTAssertTrue(HandAnalyzer.isStandardWin(counts("123m456m789m123p9m"), jokers: 1))
        // 两个癞子 + 9p 组成 789p
        XCTAssertTrue(HandAnalyzer.isStandardWin(counts("123m456m789m9p11s"), jokers: 2))
        XCTAssertFalse(HandAnalyzer.isStandardWin(counts("19m19p19s1234z"), jokers: 1))
    }

    func testSevenPairsAndOrphans() {
        XCTAssertEqual(HandAnalyzer.sevenPairs(counts("1122m3344p5566s77z"), jokers: 0, allowFour: true), 0)
        XCTAssertEqual(HandAnalyzer.sevenPairs(counts("1111m3344p5566s77z"), jokers: 0, allowFour: true), 1)
        XCTAssertNil(HandAnalyzer.sevenPairs(counts("1111m3344p5566s77z"), jokers: 0, allowFour: false))
        XCTAssertTrue(HandAnalyzer.isThirteenOrphans(counts("19m19p19s12345677z"), jokers: 0))
        XCTAssertTrue(HandAnalyzer.isThirteenOrphans(counts("19m19p19s1234567z"), jokers: 1))
    }

    func testShanten() {
        XCTAssertEqual(HandAnalyzer.regularShanten(counts("123m456m789m123p11s").c, called: 0), -1)
        XCTAssertEqual(HandAnalyzer.regularShanten(counts("123m456m789m123p1s").c, called: 0), 0)
        XCTAssertEqual(HandAnalyzer.regularShanten(counts("123m456m789m12p1s").c, called: 0), 1)
        XCTAssertEqual(HandAnalyzer.regularShanten(counts("19m19p19s1234567z").c, called: 0), 8)
        XCTAssertEqual(HandAnalyzer.thirteenOrphansShanten(counts("19m19p19s1234567z").c), 0)
        // 已碰两组，剩 7 张
        XCTAssertEqual(HandAnalyzer.regularShanten(counts("123m45p11s").c, called: 2), 0)
    }

    func testWaits() {
        let r = RuleSet.sichuan
        // 九莲宝灯：1112345678999m 听 1-9 万全部
        let nine = HandAnalyzer.waits(counts("1112345678999m"), jokers: 0, meldCount: 0, rules: r,
                                      candidates: TileKind.allPlayable).map(\.code)
        XCTAssertEqual(Set(nine), Set(["1m", "2m", "3m", "4m", "5m", "6m", "7m", "8m", "9m"]))
        // 边张 12m 只听 3m
        let edge = HandAnalyzer.waits(counts("12m456m789m123p11s"), jokers: 0, meldCount: 0, rules: r,
                                      candidates: TileKind.allPlayable).map(\.code)
        XCTAssertEqual(edge, ["3m"])
    }
}

extension TileCounts {
    func subtracting(_ s: String) -> TileCounts {
        var c = self
        for k in TileKind.parse(s) { c[k] -= 1 }
        return c
    }
}

final class ScoringTests: XCTestCase {
    func ctx(_ rules: RuleSet, _ hand: String, selfDraw: Bool = false, melds: [Meld] = []) -> WinContext {
        let kinds = TileKind.parse(hand)
        var c = WinContext(rules: rules, concealed: kinds, melds: melds, winningTile: kinds.last!, selfDraw: selfDraw)
        c.wildKind = rules.fixedWildcard
        return c
    }

    func testSichuan() {
        let r = RuleSet.sichuan
        // 平胡
        let e1 = Scorer.evaluate(ctx(r, "123456789m12355p"))
        XCTAssertEqual(e1?.totalFan, 0)
        XCTAssertEqual(e1?.items.first?.name, "平胡")
        // 清一色 2 番
        let e1b = Scorer.evaluate(ctx(r, "123456789m12355m"))
        XCTAssertEqual(e1b?.totalFan, 2)
        // 清对：3 番
        let e2 = Scorer.evaluate(ctx(r, "111333555777m99m"))
        XCTAssertEqual(e2?.items.map(\.name).contains("清对"), true)
        // 龙七对
        let e3 = Scorer.evaluate(ctx(r, "1111m3344p5566p77p"))
        XCTAssertEqual(e3?.items.first?.name, "龙七对")
        // 没打完缺门不能胡
        var c = ctx(r, "123m456m789m123p11s")
        c.missingSuit = .tiao
        XCTAssertNil(Scorer.evaluate(c))
        // 封顶 4 番
        let e4 = Scorer.evaluate(ctx(r, "1111m2233m4455m66m"))
        XCTAssertEqual(e4?.cappedFan, 4)
    }

    func testCantonese() {
        let r = RuleSet.hongKong
        // 三番起胡：鸡糊不能胡
        var c = ctx(r, "123m456p789s234m55s")
        c.flowers = [TileKind(.flower, 3)]
        c.seatWind = .east
        XCTAssertNil(Scorer.evaluate(c))
        // 清一色 7 番
        var c2 = ctx(r, "123456789m12355m")
        c2.flowers = [TileKind(.flower, 2)]
        XCTAssertGreaterThanOrEqual(Scorer.evaluate(c2)?.totalFan ?? 0, 7)
        // 大三元
        let c3 = ctx(r, "555666777z123m99p")
        XCTAssertEqual(Scorer.evaluate(c3)?.items.contains(where: { $0.name == "大三元" }), true)
    }

    func testHongzhong() {
        let r = RuleSet.hongzhong
        let e = Scorer.evaluate(ctx(r, "123m456m789m12p5z11s", selfDraw: true))
        XCTAssertNotNil(e)
        XCTAssertFalse(e!.items.contains { $0.name == "无红中" })
        let e2 = Scorer.evaluate(ctx(r, "5555z123m456p", selfDraw: true))
        XCTAssertNotNil(e2, "四红中直接胡")
    }
}

/// 让四个 AI 打几百局，检查引擎不会卡死、牌不会凭空多出或消失、分数总和守恒。
final class SimulationTests: XCTestCase {
    func runSimulation(_ rules: RuleSet, hands: Int, seed: UInt64) throws -> (wins: Int, draws: Int) {
        let game = MahjongGame(rules: rules, seed: seed, names: ["东", "南", "西", "北"])
        let ais = (0..<4).map { MahjongAI(personality: AIPersonality.presets[$0 % 3]) }
        var wins = 0
        var draws = 0
        var potBefore = 0
        var events = game.startHand()
        for _ in 0..<hands {
            var steps = 0
            loop: while true {
                steps += 1
                XCTAssertLessThan(steps, 2000, "一局步数过多，可能卡死")
                if steps > 2000 { break }
                switch game.pending {
                case .exchange(let waiting):
                    for s in waiting.sorted() {
                        events = try game.submit(.exchange(ais[s].chooseExchange(view: game.view(for: s))), seat: s)
                    }
                case .missingSuit(let waiting):
                    for s in waiting.sorted() {
                        events = try game.submit(.missingSuit(ais[s].chooseMissingSuit(view: game.view(for: s))), seat: s)
                    }
                case .turn(let opts):
                    let d = ais[opts.seat].chooseTurn(view: game.view(for: opts.seat), options: opts)
                    events = try game.submit(d, seat: opts.seat)
                case .claim(let w):
                    for s in w.waiting.sorted() {
                        let d = ais[s].chooseClaim(view: game.view(for: s), tile: w.tile, options: w.options[s] ?? [])
                        events = try game.submit(d, seat: s)
                        if case .claim = game.pending {} else { break }
                    }
                case .handOver(let result):
                    if result.wins.isEmpty { draws += 1 } else { wins += result.wins.count }
                    XCTAssertEqual(result.deltas.reduce(0, +) + game.pot - potBefore, 0, "一局输赢总和必须为 0（立直棒留在桌上的要算上）")
                    potBefore = game.pot
                    break loop
                case .idle:
                    XCTFail("引擎空闲")
                    break loop
                }
                checkConservation(game)
            }
            _ = events
            events = game.startNextHand()
        }
        XCTAssertEqual(game.players.map(\.score).reduce(0, +) + game.pot, rules.startingScore * 4)
        return (wins, draws)
    }

    func checkConservation(_ game: MahjongGame) {
        var ids = Set<Int>()
        var count = 0
        for p in game.players {
            for t in p.hand + p.discards + p.flowers + p.loneKongs + p.melds.flatMap(\.tiles) {
                ids.insert(t.id); count += 1
            }
        }
        // 胡掉的牌（点炮）从河里移到了赢家，那张不在任何手里：允许少几张
        let wallLeft = game.wall.totalCount - game.wall.takenCount
        XCTAssertEqual(ids.count, count, "同一张牌出现在两个地方")
        XCTAssertLessThanOrEqual(count + wallLeft, game.wall.totalCount)
        XCTAssertGreaterThanOrEqual(count + wallLeft, game.wall.totalCount - 8)
    }

}

// 每种新玩法单独一个用例，可以并行跑
final class LocalSimulationTests: XCTestCase {
    private func sim(_ id: VariantID, hands: Int = 60, few: Bool = false) throws {
        let t = SimulationTests(), r = RuleSet.preset(id)
        let res = try t.runSimulation(r, hands: hands, seed: 7)
        print("[\(r.name)] 胡 \(res.wins) 次，流局 \(res.draws) 局 / \(hands)")
        XCTAssertGreaterThan(res.wins, few ? 0 : hands / 4, "\(r.name) 胡得太少")
    }
    func testSichuan() throws { try sim(.sichuanBloodBattle) }
    func testHongzhong() throws { try sim(.hongzhong112) }
    func testTuidao() throws { try sim(.guangdongTuidao136) }
    func testBaizhang() throws { try sim(.guangdong100) }
    func testJiPing() throws { try sim(.cantoneseJiPing) }
    func testHongKong() throws { try sim(.hongKongOldStyle, few: true) }
    func testGuobiao() throws { try sim(.guobiao, hands: 30, few: true) }
    func testTaiwan() throws { try sim(.taiwan16) }
    func testRiichi() throws { try sim(.riichi) }
    func testShanghai() throws { try sim(.shanghai) }
    func testWuhan() throws { try sim(.wuhan) }
    func testChangsha() throws { try sim(.changsha) }
    func testHangzhou() throws { try sim(.hangzhou) }
    func testDongbei() throws { try sim(.dongbei) }
    func testFuzhou() throws { try sim(.fuzhou) }
    func testGuiyang() throws { try sim(.guiyang) }
    func testWuxi() throws { try sim(.wuxi) }
}

final class GuobiaoTests: XCTestCase {
    func ev(_ hand: String, selfDraw: Bool = false, melds: [Meld] = [], rules: RuleSet = .guobiao) -> WinEvaluation? {
        let k = TileKind.parse(hand)
        var c = WinContext(rules: rules, concealed: k, melds: melds, winningTile: k.last!, selfDraw: selfDraw)
        c.seatWind = .south
        c.roundWind = .east
        return Scorer.evaluate(c)
    }
    func names(_ e: WinEvaluation?) -> Set<String> { Set(e?.items.map(\.name) ?? []) }

    func testBigFans() {
        XCTAssertTrue(names(ev("19m19p19s12345677z")).contains("十三幺"))
        XCTAssertTrue(names(ev("111222333444z55z")).contains("大四喜"))
        XCTAssertTrue(names(ev("555666777z123m99p")).contains("大三元"))
        XCTAssertTrue(names(ev("1112345678999m5m")).contains("九莲宝灯"))
        XCTAssertTrue(names(ev("22334466888s666z")).contains("绿一色"))
        XCTAssertTrue(names(ev("1122334455667m7m")).contains("连七对"))
    }

    func testCommonFans() {
        // 清一色 + 清龙
        let e = ev("123456789m11123m")
        XCTAssertTrue(names(e).contains("清一色"))
        XCTAssertTrue(names(e).contains("清龙"))
        XCTAssertFalse(names(e).contains("无字"), "清一色不计无字")
        // 七对
        XCTAssertTrue(names(ev("1133m5577p2299s44z")).contains("七对"))
        // 全不靠
        XCTAssertTrue(names(ev("147m258p369s12345z")).contains("全不靠"))
        // 七星不靠
        XCTAssertTrue(names(ev("147m25p36s1234567z")).contains("七星不靠"))
        // 组合龙 + 一组 + 将
        XCTAssertTrue(names(ev("147m258p369s123m55z")).contains("组合龙"))
    }

    func testMinimumEight() {
        // 平和 + 断幺 等凑不够 8 番，不能和
        XCTAssertNil(ev("234m456p678s345m88p"))
        // 混一色 6 + 门前清 2 = 8 能和
        XCTAssertNotNil(ev("123456m789m111z22z"))
    }

    func testTaiwan() {
        let r = RuleSet.taiwan
        let k = TileKind.parse("123m456m789m123p456p55s")
        XCTAssertEqual(k.count, 17)
        var c = WinContext(rules: r, concealed: k, melds: [], winningTile: k.last!, selfDraw: true)
        c.seatWind = .east
        let e = Scorer.evaluate(c)
        XCTAssertNotNil(e)
        XCTAssertTrue(e!.items.contains { $0.name == "门清自摸" })
        XCTAssertEqual(HandAnalyzer.regularShanten(TileCounts(k).c, called: 0, targetSets: 5), -1)
    }
}

final class ShuffleTests: XCTestCase {
    /// 每种牌落在牌墙每个位置的机会应该一样；同种牌也不该扎堆。
    func testShuffleIsUniform() {
        let n = 20000, all = RuleSet.hongzhong.tileSet.makeTiles(), kinds = all.count / 4
        var first = [Int](repeating: 0, count: kinds), middle = first, pairs = 0
        var rng = SeededRandom(seed: 99)
        for _ in 0..<n {
            let t = all.shuffled(using: &rng)
            first[t[0].id / 4] += 1
            middle[t[57].id / 4] += 1
            for i in 1..<t.count where t[i].kind == t[i - 1].kind { pairs += 1 }
        }
        let e = Double(n) / Double(kinds)
        for counts in [first, middle] {
            let chi = counts.reduce(0.0) { $0 + pow(Double($1) - e, 2) / e }
            XCTAssertLessThan(chi, 56)                       // 27 个自由度，99.9% 分位 ≈ 55.5
        }
        XCTAssertEqual(Double(pairs) / Double(n), 3, accuracy: 0.06)   // 理论值 112 × 3/112 ≈ 3
    }

    func testHorseCounts() throws {
        for (count, all) in [(0, false), (2, false), (8, false), (1, true)] {
            var r = RuleSet.hongzhong
            r.horseCount = count; r.horseAllHit = all
            let g = MahjongGame(rules: r, seed: 5, names: ["a", "b", "c", "d"])
            var events = g.startHand(), wins: [WinRecord] = [], guardCount = 0
            let ai = MahjongAI(personality: AIPersonality.presets[0])
            while guardCount < 2000 {
                guardCount += 1
                for case .won(let w) in events { wins.append(w) }
                if case .handOver = g.pending { break }
                switch g.pending {
                case .turn(let o): events = try g.submit(ai.chooseTurn(view: g.view(for: o.seat), options: o), seat: o.seat)
                case .claim(let w):
                    let s = w.waiting.min()!
                    events = try g.submit(ai.chooseClaim(view: g.view(for: s), tile: w.tile, options: w.options[s] ?? []), seat: s)
                default: events = []
                }
            }
            let w = try XCTUnwrap(wins.first)
            XCTAssertLessThanOrEqual(w.horses.count, count + (count > 1 ? 2 : 0))
            if all { XCTAssertEqual(w.horses.count, 1); XCTAssertGreaterThan(w.horsePoints, 0) }
            XCTAssertEqual(w.deltas[w.seat], w.evaluation.pointsPerPayer * (1 + w.horsePoints) * 3)
            XCTAssertEqual(w.deltas.reduce(0, +), 0)
        }
    }
}
