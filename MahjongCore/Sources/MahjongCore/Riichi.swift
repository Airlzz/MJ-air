import Foundation

/// 日本麻将：役、符、点数。
public enum Riichi {
    /// 指示牌的下一张是宝牌。三元牌的顺序是 白 → 发 → 中 → 白。
    public static func dora(after k: TileKind) -> TileKind {
        switch k {
        case .white: return .green
        case .green: return .red
        case .red: return .white
        default: return k.successor
        }
    }

    public static func basic(fan: Int, fu: Int) -> Int {
        switch fan {
        case 13...: return 8000 * (fan / 13)
        case 11...12: return 6000
        case 8...10: return 4000
        case 6...7: return 3000
        case 5: return 2000
        default: return min(2000, fu << (2 + fan))
        }
    }
    /// 满贯以上的叫法。
    public static func limitName(fan: Int, fu: Int) -> String? {
        switch fan {
        case 26...: return "双倍役满"
        case 13...: return "役满"
        case 11...12: return "三倍满"
        case 8...10: return "倍满"
        case 6...7: return "跳满"
        default: return basic(fan: fan, fu: fu) >= 2000 ? "满贯" : nil
        }
    }

    static func evaluate(_ ctx: WinContext, _ shapes: [WinShape]) -> WinEvaluation? {
        var best: WinEvaluation?
        func offer(_ items: [FanItem], _ fu: Int, _ shape: WinShape) {
            guard !items.isEmpty else { return }
            let fan = items.reduce(0) { $0 + $1.fan }, b = basic(fan: fan, fu: fu)
            let pts = (b * (ctx.isDealer ? 6 : 4) + 99) / 100 * 100
            if best == nil || pts > best!.pointsPerPayer || (pts == best!.pointsPerPayer && fan > best!.totalFan) {
                best = WinEvaluation(items: items, totalFan: fan, cappedFan: fan, pointsPerPayer: pts, shape: shape, fu: fu)
            }
        }
        for s in shapes {
            switch s {
            case .thirteenOrphans: offer([FanItem("国士无双", 13)] + luck(ctx, yakuman: true), 30, s)
            case .sevenPairs:
                let k = ctx.concealed
                if k.allSatisfy(\.isHonor) { offer([FanItem("字一色", 13)] + luck(ctx, yakuman: true), 25, s); continue }
                if luck(ctx, yakuman: true).count > 0 { offer(luck(ctx, yakuman: true), 25, s); continue }
                var items = luck(ctx, yakuman: false) + [FanItem("七对子", 2)]
                if k.allSatisfy({ !$0.isTerminalOrHonor }) { items.append(FanItem("断幺九", 1)) }
                if k.allSatisfy(\.isTerminalOrHonor) { items.append(FanItem("混老头", 2)) }
                items += flushItems(ctx, open: false)
                offer(items + doraItems(ctx), 25, s)
            case .standard(let d): standard(ctx, d, s, offer)
            default: break
            }
        }
        return best
    }

    /// 跟牌型无关的役。
    private static func luck(_ c: WinContext, yakuman: Bool) -> [FanItem] {
        if yakuman { return c.heavenly ? [FanItem("天和", 13)] : c.earthly ? [FanItem("地和", 13)] : [] }
        var o: [FanItem] = []
        if c.doubleReady { o.append(FanItem("两立直", 2)) } else if c.ready { o.append(FanItem("立直", 1)) }
        if c.ippatsu { o.append(FanItem("一发", 1)) }
        if c.isMenQian && c.selfDraw { o.append(FanItem("门前清自摸和", 1)) }
        if c.kongReplacement { o.append(FanItem("岭上开花", 1)) }
        else if c.lastTile { o.append(FanItem(c.selfDraw ? "海底摸月" : "河底捞鱼", 1)) }
        if c.robKong { o.append(FanItem("抢杠", 1)) }
        return o
    }
    private static func flushItems(_ c: WinContext, open: Bool) -> [FanItem] {
        switch Scorer.flush(c) {
        case .pure: return [FanItem("清一色", open ? 5 : 6)]
        case .mixed: return [FanItem("混一色", open ? 2 : 3)]
        default: return []
        }
    }
    private static func doraItems(_ c: WinContext) -> [FanItem] {
        let all = c.concealed + c.melds.flatMap { $0.tiles.map(\.kind) }
        let n = c.dora.map(dora).reduce(0) { a, k in a + all.filter { $0 == k }.count }
        let u = c.ura.map(dora).reduce(0) { a, k in a + all.filter { $0 == k }.count }
        return (n > 0 ? [FanItem("宝牌", n)] : []) + (u > 0 ? [FanItem("里宝牌", u)] : [])
    }

    private struct Group { var block: Block; var concealed: Bool; var fromHand: Bool }

    private static func standard(_ c: WinContext, _ d: Decomposition, _ shape: WinShape, _ offer: ([FanItem], Int, WinShape) -> Void) {
        let open = !c.isMenQian
        // 胡的那张可以算进不同的面子，听法和符都不一样：每种都算，取最大
        var spots: [Int] = d.sets.indices.filter { d.sets[$0].kinds.contains(c.winningTile) }
        if d.pair == c.winningTile { spots.append(-1) }
        for spot in Set(spots) {
            var g = d.sets.enumerated().map { i, b in Group(block: b, concealed: c.selfDraw || i != spot || b.isSequence, fromHand: true) }
            g += c.melds.map { Group(block: $0.asBlock, concealed: $0.isConcealed, fromHand: false) }
            let trip = g.filter { $0.block.isTripletOrKong }, seq = g.filter { $0.block.isSequence }
            let kinds = g.flatMap { $0.block.kinds } + [d.pair, d.pair]
            let ankou = trip.filter(\.concealed).count
            let kan = c.melds.filter { $0.kind.isKong }.count
            let dragons = trip.filter { $0.block.base.suit == .dragon }.count, winds = trip.filter { $0.block.base.suit == .wind }.count

            // 役满
            var yakuman = luck(c, yakuman: true)
            if ankou == 4 { yakuman.append(FanItem("四暗刻", 13)) }
            if dragons == 3 { yakuman.append(FanItem("大三元", 13)) }
            if winds == 4 { yakuman.append(FanItem("大四喜", 13)) } else if winds == 3 && d.pair.suit == .wind { yakuman.append(FanItem("小四喜", 13)) }
            if kinds.allSatisfy(\.isHonor) { yakuman.append(FanItem("字一色", 13)) }
            if kinds.allSatisfy(\.isTerminal) { yakuman.append(FanItem("清老头", 13)) }
            if kinds.allSatisfy(\.isGreen) { yakuman.append(FanItem("绿一色", 13)) }
            if kan == 4 { yakuman.append(FanItem("四杠子", 13)) }
            if Scorer.isNineGates(c) { yakuman.append(FanItem("九莲宝灯", 13)) }
            if !yakuman.isEmpty { offer(yakuman, 30, shape); continue }

            // 听法
            var badWait = spot == -1
            var twoSided = false
            if spot >= 0, case .sequence(let k) = d.sets[spot] {
                let off = c.winningTile.index - k.index
                if off == 1 || (off == 2 && k.rank == 1) || (off == 0 && k.rank == 7) { badWait = true } else { twoSided = true }
            }
            let valuePair = (d.pair.suit == .dragon ? 1 : 0) + (d.pair == c.seatWind ? 1 : 0) + (d.pair == c.roundWind ? 1 : 0)
            let pinfu = !open && seq.count == 4 && valuePair == 0 && twoSided

            // 符
            var fu = 20
            if !open && !c.selfDraw { fu += 10 }
            if c.selfDraw && !pinfu { fu += 2 }
            fu += valuePair * 2
            if badWait { fu += 2 }
            for t in trip {
                var v = t.concealed ? 4 : 2
                if t.block.base.isTerminalOrHonor { v *= 2 }
                if case .kong = t.block { v *= 4 }
                fu += v
            }
            if fu == 20 && open { fu = 30 }
            fu = (fu + 9) / 10 * 10

            var y = luck(c, yakuman: false)
            if pinfu { y.append(FanItem("平和", 1)) }
            if kinds.allSatisfy({ !$0.isTerminalOrHonor }) { y.append(FanItem("断幺九", 1)) }
            for t in trip {
                let k = t.block.base
                if k.suit == .dragon { y.append(FanItem("役牌 \(k.name)", 1)) }
                if k == c.seatWind { y.append(FanItem("自风 \(k.name)", 1)) }
                if k == c.roundWind { y.append(FanItem("场风 \(k.name)", 1)) }
            }
            if !open {
                let same = Dictionary(grouping: seq.map(\.block), by: { $0 }).values.reduce(0) { $0 + $1.count / 2 }
                if same == 2 { y.append(FanItem("二杯口", 3)) } else if same == 1 { y.append(FanItem("一杯口", 1)) }
            }
            let starts = Set(seq.map { $0.block.base }), tb = Set(trip.map { $0.block.base })
            if (1...7).contains(where: { r in [Suit.wan, .tiao, .tong].allSatisfy { starts.contains(TileKind($0, r)) } }) { y.append(FanItem("三色同顺", open ? 1 : 2)) }
            if (1...9).contains(where: { r in [Suit.wan, .tiao, .tong].allSatisfy { tb.contains(TileKind($0, r)) } }) { y.append(FanItem("三色同刻", 2)) }
            if [Suit.wan, .tiao, .tong].contains(where: { s in [1, 4, 7].allSatisfy { starts.contains(TileKind(s, $0)) } }) { y.append(FanItem("一气通贯", open ? 1 : 2)) }
            if trip.count == 4 { y.append(FanItem("对对和", 2)) }
            if ankou == 3 { y.append(FanItem("三暗刻", 2)) }
            if kan == 3 { y.append(FanItem("三杠子", 2)) }
            if dragons == 2 && d.pair.suit == .dragon { y.append(FanItem("小三元", 2)) }
            if kinds.allSatisfy(\.isTerminalOrHonor) { y.append(FanItem("混老头", 2)) }
            else if g.allSatisfy({ $0.block.kinds.contains(where: \.isTerminalOrHonor) }) && d.pair.isTerminalOrHonor {
                if kinds.contains(where: \.isHonor) { y.append(FanItem("混全带幺九", open ? 1 : 2)) } else { y.append(FanItem("纯全带幺九", open ? 2 : 3)) }
            }
            y += flushItems(c, open: open)
            if y.isEmpty { continue }           // 一番缚：没有役，只有宝牌不能和
            offer(y + doraItems(c), fu, shape)
        }
    }
}
