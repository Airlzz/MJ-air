import Foundation

/// 国标麻将（中国麻将竞赛规则）81 番 与 台湾十六张 计台。
extension Scorer {

    // MARK: - 国标番值表

    static let gbValues: [String: Int] = [
        // 88
        "大四喜": 88, "大三元": 88, "绿一色": 88, "九莲宝灯": 88, "四杠": 88, "连七对": 88, "十三幺": 88,
        // 64
        "清幺九": 64, "小四喜": 64, "小三元": 64, "字一色": 64, "四暗刻": 64, "一色双龙会": 64,
        // 48
        "一色四同顺": 48, "一色四节高": 48,
        // 32
        "一色四步高": 32, "三杠": 32, "混幺九": 32,
        // 24
        "七对": 24, "七星不靠": 24, "全双刻": 24, "清一色": 24, "一色三同顺": 24, "一色三节高": 24,
        "全大": 24, "全中": 24, "全小": 24,
        // 16
        "清龙": 16, "三色双龙会": 16, "一色三步高": 16, "全带五": 16, "三同刻": 16, "三暗刻": 16,
        // 12
        "全不靠": 12, "组合龙": 12, "大于五": 12, "小于五": 12, "三风刻": 12,
        // 8
        "花龙": 8, "推不倒": 8, "三色三同顺": 8, "三色三节高": 8, "无番和": 8, "妙手回春": 8,
        "海底捞月": 8, "杠上开花": 8, "抢杠和": 8,
        // 6
        "碰碰和": 6, "混一色": 6, "三色三步高": 6, "五门齐": 6, "全求人": 6, "双暗杠": 6, "双箭刻": 6,
        // 4
        "全带幺": 4, "不求人": 4, "双明杠": 4, "和绝张": 4,
        // 2
        "箭刻": 2, "圈风刻": 2, "门风刻": 2, "门前清": 2, "平和": 2, "四归一": 2, "双同刻": 2,
        "双暗刻": 2, "暗杠": 2, "断幺": 2,
        // 1
        "一般高": 1, "喜相逢": 1, "连六": 1, "老少副": 1, "幺九刻": 1, "明杠": 1, "缺一门": 1,
        "无字": 1, "边张": 1, "嵌张": 1, "单钓将": 1, "自摸": 1, "花牌": 1,
    ]

    /// 不计原则：有左边的番，就不再计右边这些。
    static let gbExclusions: [String: [String]] = [
        "大四喜": ["圈风刻", "门风刻", "三风刻", "碰碰和", "幺九刻", "小四喜"],
        "大三元": ["箭刻", "双箭刻", "小三元"],
        "绿一色": ["混一色"],
        "九莲宝灯": ["清一色", "门前清", "不求人", "幺九刻", "无字"],
        "四杠": ["单钓将", "三杠", "双明杠", "双暗杠", "明杠", "暗杠", "碰碰和"],
        "连七对": ["清一色", "七对", "门前清", "不求人", "单钓将", "无字"],
        "十三幺": ["五门齐", "门前清", "不求人", "单钓将", "混幺九", "全带幺"],
        "清幺九": ["碰碰和", "双同刻", "三同刻", "幺九刻", "全带幺", "无字", "混幺九"],
        "小四喜": ["三风刻", "幺九刻"],
        "小三元": ["箭刻", "双箭刻"],
        "字一色": ["碰碰和", "全带幺", "幺九刻", "混幺九"],
        "四暗刻": ["门前清", "碰碰和", "三暗刻", "双暗刻", "不求人"],
        "一色双龙会": ["平和", "七对", "清一色", "一般高", "老少副", "无字"],
        "一色四同顺": ["一色三同顺", "一色三节高", "一般高", "四归一"],
        "一色四节高": ["一色三同顺", "一色三节高", "碰碰和"],
        "一色四步高": ["一色三步高"],
        "三杠": ["双明杠", "双暗杠", "明杠", "暗杠"],
        "混幺九": ["碰碰和", "幺九刻", "全带幺"],
        "七对": ["门前清", "不求人", "单钓将"],
        "七星不靠": ["全不靠", "五门齐", "门前清", "不求人", "单钓将"],
        "全双刻": ["碰碰和", "断幺"],
        "清一色": ["无字"],
        "一色三同顺": ["一色三节高", "一般高"],
        "一色三节高": ["一色三同顺"],
        "全大": ["无字", "大于五"],
        "全中": ["无字", "断幺"],
        "全小": ["无字", "小于五"],
        "清龙": ["连六", "老少副"],
        "三色双龙会": ["喜相逢", "老少副", "无字", "平和"],
        "全带五": ["断幺"],
        "三同刻": ["双同刻"],
        "三暗刻": ["双暗刻"],
        "全不靠": ["五门齐", "门前清", "不求人", "单钓将"],
        "大于五": ["无字"],
        "小于五": ["无字"],
        "三风刻": ["幺九刻"],
        "推不倒": ["缺一门"],
        "妙手回春": ["自摸"],
        "杠上开花": ["自摸"],
        "抢杠和": ["和绝张"],
        "全求人": ["单钓将"],
        "双暗杠": ["暗杠", "双暗刻"],
        "双箭刻": ["箭刻"],
        "不求人": ["门前清", "自摸"],
        "平和": ["无字"],
        "断幺": ["无字"],
        "碰碰和": [],
    ]

    struct GBSet {
        enum Kind { case seq, tri, kong }
        let kind: Kind
        let base: TileKind
        let concealed: Bool     // 暗刻 / 暗杠 / 门内顺子
        let isTriplet: Bool
        init(_ kind: Kind, _ base: TileKind, concealed: Bool) {
            self.kind = kind
            self.base = base
            self.concealed = concealed
            self.isTriplet = kind != .seq
        }
        var kinds: [TileKind] {
            kind == .seq ? [base, TileKind(base.index + 1), TileKind(base.index + 2)] : [base, base, base]
        }
    }

    /// 只听一张时：边张 / 嵌张 / 单钓将。
    static func singleWaitKind(_ ctx: WinContext, pair: TileKind?, seqs: [TileKind]) -> String? {
        var hand = ctx.concealed
        guard let i = hand.firstIndex(of: ctx.winningTile) else { return nil }
        hand.remove(at: i)
        let waits = HandAnalyzer.waits(TileCounts(hand), jokers: 0, meldCount: ctx.melds.count, rules: ctx.rules,
                                       candidates: TileKind.allPlayable)
        guard waits.count == 1 else { return nil }
        let w = ctx.winningTile
        if pair == w { return "单钓将" }
        for b in seqs where b.suit == w.suit && (b.index...b.index + 2).contains(w.index) {
            if w.index == b.index + 1 { return "嵌张" }
            if (b.rank == 1 && w.rank == 3) || (b.rank == 7 && w.rank == 7) { return "边张" }
        }
        return nil
    }

    static func guobiao(_ ctx: WinContext, _ shape: WinShape) -> [FanItem] {
        var fans: [String: Int] = [:]
        func add(_ n: String, _ times: Int = 1) { if times > 0 { fans[n, default: 0] += times } }

        let all = ctx.allNaturalKinds
        let counts = TileCounts(all)
        let numbered = all.filter(\.isNumbered)
        let suits = Set(numbered.map(\.suit))
        let hasHonor = all.contains(where: \.isHonor)
        let hasWind = all.contains { $0.suit == .wind }
        let hasDragon = all.contains { $0.suit == .dragon }
        let exposedMelds = ctx.melds.filter { !$0.isConcealed }

        // —— 和牌方式 ——
        if ctx.selfDraw { add("自摸") }
        if ctx.lastTile { add(ctx.selfDraw ? "妙手回春" : "海底捞月") }
        if ctx.kongReplacement { add("杠上开花") }
        if ctx.robKong { add("抢杠和") }
        if ctx.lastOfKind && !ctx.robKong { add("和绝张") }
        if exposedMelds.isEmpty { add(ctx.selfDraw ? "不求人" : "门前清") }
        if ctx.melds.count == 4 && exposedMelds.count == 4 && !ctx.selfDraw { add("全求人") }

        // —— 牌的构成 ——
        if suits.count == 1 && !hasHonor { add("清一色") }
        if suits.count == 1 && hasHonor { add("混一色") }
        if suits.isEmpty && hasHonor { add("字一色") }
        if suits.count == 3 && hasWind && hasDragon { add("五门齐") }
        if suits.count == 2 { add("缺一门") }
        if !hasHonor { add("无字") }
        if all.allSatisfy({ $0.isNumbered && !$0.isTerminal }) { add("断幺") }
        if all.allSatisfy(\.isGreen) { add("绿一色") }
        let reversible: Set<TileKind> = Set([1, 2, 3, 4, 5, 8, 9].map { TileKind(.tong, $0) }
                                            + [2, 4, 5, 6, 8, 9].map { TileKind(.tiao, $0) } + [TileKind.white])
        if all.allSatisfy({ reversible.contains($0) }) { add("推不倒") }
        if !hasHonor {
            let ranks = numbered.map(\.rank)
            if ranks.allSatisfy({ $0 >= 7 }) { add("全大") }
            else if ranks.allSatisfy({ (4...6).contains($0) }) { add("全中") }
            else if ranks.allSatisfy({ $0 <= 3 }) { add("全小") }
            else if ranks.allSatisfy({ $0 >= 6 }) { add("大于五") }
            else if ranks.allSatisfy({ $0 <= 4 }) { add("小于五") }
        }
        if isNineGates(ctx) { add("九莲宝灯") }
        for f in ctx.flowers where f.isFlower { _ = f; add("花牌") }

        switch shape {
        case .thirteenOrphans:
            add("十三幺")
        case .knitted(let seven):
            add(seven ? "七星不靠" : "全不靠")
        case .sevenPairs:
            let ks = (0..<34).filter { counts.c[$0] > 0 }
            if suits.count == 1 && !hasHonor && ks.count == 7 && ks.last! - ks.first! == 6 {
                add("连七对")
            } else {
                add("七对")
            }
            add("四归一", counts.c.filter { $0 == 4 }.count)
        case .standard(let d), .knittedStraight(let d):
            if case .knittedStraight = shape { add("组合龙") }
            var sets: [GBSet] = []
            for m in ctx.melds {
                switch m.kind {
                case .chi: sets.append(GBSet(.seq, m.baseKind, concealed: false))
                case .pong: sets.append(GBSet(.tri, m.baseKind, concealed: false))
                case .kong(let k): sets.append(GBSet(.kong, m.baseKind, concealed: k == .concealed))
                }
            }
            // 点炮时，胡的那张如果只能放进某个刻子，这个刻子算明刻
            let winUsedElsewhere = d.pair == ctx.winningTile
                || d.sets.contains { $0.isSequence && $0.kinds.contains(ctx.winningTile) }
            var exposedOne = false
            for b in d.sets {
                switch b {
                case .sequence(let k): sets.append(GBSet(.seq, k, concealed: true))
                case .triplet(let k), .kong(let k):
                    var concealed = true
                    if !ctx.selfDraw && !winUsedElsewhere && k == ctx.winningTile && !exposedOne {
                        concealed = false
                        exposedOne = true
                    }
                    sets.append(GBSet(.tri, k, concealed: concealed))
                case .pair: break
                }
            }
            gbSets(sets, pair: d.pair, ctx: ctx, counts: counts, add: add)
            if case .knittedStraight = shape {
                // 组合龙的九张不是面子，按整手牌算的“全带”类番不成立
                for n in ["全带幺", "全带五", "全双刻", "混幺九", "清幺九", "平和"] { fans.removeValue(forKey: n) }
            }
            if case .standard = shape {
                let seqs = sets.filter { $0.kind == .seq }.map(\.base)
                if let w = singleWaitKind(ctx, pair: d.pair, seqs: seqs) { add(w) }
            }
        }

        // 不计原则
        var removed = Set<String>()
        for name in fans.keys.sorted(by: { (gbValues[$0] ?? 0) > (gbValues[$1] ?? 0) }) where !removed.contains(name) {
            for ex in gbExclusions[name] ?? [] { removed.insert(ex) }
        }
        for r in removed { fans.removeValue(forKey: r) }
        // 自摸“不求人”已包含自摸
        var items = fans.map { name, times in
            FanItem(times > 1 ? "\(name) ×\(times)" : name, (gbValues[name] ?? 0) * times)
        }
        let nonFlower = items.filter { !$0.name.hasPrefix("花牌") }.reduce(0) { $0 + $1.fan }
        if nonFlower == 0 { items.append(FanItem("无番和", 8)) }
        return items.sorted { $0.fan > $1.fan }
    }

    /// 面子相关的番：刻子、杠、顺子组合。
    static func gbSets(_ sets: [GBSet], pair: TileKind, ctx: WinContext, counts: TileCounts, add: (String, Int) -> Void) {
        let tris = sets.filter(\.isTriplet)
        let seqs = sets.filter { $0.kind == .seq }
        let allBlocksKinds = sets.map(\.kinds) + [[pair, pair]]

        // 杠
        let kongs = sets.filter { $0.kind == .kong }
        let anKong = kongs.filter(\.concealed).count
        let mingKong = kongs.count - anKong
        switch kongs.count {
        case 4: add("四杠", 1)
        case 3: add("三杠", 1)
        case 2:
            if anKong == 2 { add("双暗杠", 1) } else if mingKong == 2 { add("双明杠", 1) } else { add("明杠", 1); add("暗杠", 1) }
        case 1: add(anKong == 1 ? "暗杠" : "明杠", 1)
        default: break
        }
        // 暗刻
        let an = tris.filter(\.concealed).count
        if an == 4 { add("四暗刻", 1) } else if an == 3 { add("三暗刻", 1) } else if an == 2 { add("双暗刻", 1) }
        if tris.count == 4 { add("碰碰和", 1) }

        // 箭刻 / 风刻
        let dragonT = tris.filter { $0.base.suit == .dragon }
        let windT = tris.filter { $0.base.suit == .wind }
        if dragonT.count == 3 { add("大三元", 1) }
        else if dragonT.count == 2 && pair.suit == .dragon { add("小三元", 1) }
        else if dragonT.count == 2 { add("双箭刻", 1) }
        else if dragonT.count == 1 { add("箭刻", 1) }
        var bigWind = false
        if windT.count == 4 { add("大四喜", 1); bigWind = true }
        else if windT.count == 3 && pair.suit == .wind { add("小四喜", 1); bigWind = true }
        else if windT.count == 3 { add("三风刻", 1); bigWind = true }
        var yaojiu = 0
        for t in tris {
            if t.base.suit == .wind {
                var counted = false
                if !bigWind && t.base == ctx.roundWind { add("圈风刻", 1); counted = true }
                if !bigWind && t.base == ctx.seatWind { add("门风刻", 1); counted = true }
                if !counted && !bigWind { yaojiu += 1 }
            } else if t.base.isTerminal {
                yaojiu += 1
            }
        }
        add("幺九刻", yaojiu)

        // 幺九 / 五 / 双刻
        let allTerminalOrHonor = allBlocksKinds.joined().allSatisfy(\.isTerminalOrHonor)
        if tris.count == 4 && allTerminalOrHonor {
            add(allBlocksKinds.joined().contains(where: \.isHonor) ? "混幺九" : "清幺九", 1)
        }
        if allBlocksKinds.allSatisfy({ $0.contains(where: \.isTerminalOrHonor) }) && !allTerminalOrHonor { add("全带幺", 1) }
        if allBlocksKinds.allSatisfy({ $0.contains { $0.isNumbered && $0.rank == 5 } }) { add("全带五", 1) }
        if tris.count == 4 && allBlocksKinds.joined().allSatisfy({ $0.isNumbered && $0.rank % 2 == 0 }) { add("全双刻", 1) }

        // 同刻、节高
        let numTris = tris.filter { $0.base.isNumbered }
        let byRank = Dictionary(grouping: numTris, by: { $0.base.rank })
        let maxSame = byRank.values.map { Set($0.map(\.base.suit)).count }.max() ?? 0
        if maxSame == 3 { add("三同刻", 1) } else if maxSame == 2 { add("双同刻", 1) }
        let bySuit = Dictionary(grouping: numTris, by: { $0.base.suit })
        var stepTriFound = false
        for (_, ts) in bySuit {
            let r = Set(ts.map(\.base.rank)).sorted()
            if r.count == 4 && r.last! - r.first! == 3 { add("一色四节高", 1); stepTriFound = true }
            else if longestRun(r) >= 3 { add("一色三节高", 1); stepTriFound = true }
        }
        if !stepTriFound && numTris.count >= 3 {
            for a in numTris { for b in numTris { for c in numTris {
                if Set([a.base.suit, b.base.suit, c.base.suit]).count == 3 && b.base.rank == a.base.rank + 1 && c.base.rank == a.base.rank + 2 {
                    stepTriFound = true
                }
            } } }
            if stepTriFound { add("三色三节高", 1) }
        }

        // 四归一：四张同样的牌没有开杠
        for i in 0..<34 where counts.c[i] == 4 && !sets.contains(where: { $0.kind == .kong && $0.base.index == i }) {
            add("四归一", 1)
        }

        // 平和
        if seqs.count == 4 && pair.isNumbered { add("平和", 1) }

        // 顺子组合
        gbSequenceFans(seqs.map(\.base), pair: pair, add: add)
    }

    static func longestRun(_ sorted: [Int]) -> Int {
        var best = sorted.isEmpty ? 0 : 1, cur = 1
        for i in 1..<max(1, sorted.count) where sorted.count > 1 {
            cur = sorted[i] == sorted[i - 1] + 1 ? cur + 1 : 1
            best = max(best, cur)
        }
        return best
    }

    static func gbSequenceFans(_ seqs: [TileKind], pair: TileKind, add: (String, Int) -> Void) {
        var used = Set<Int>()
        let n = seqs.count
        func sameSuit(_ ix: [Int]) -> Bool { Set(ix.map { seqs[$0].suit }).count == 1 }
        func diffSuits(_ ix: [Int]) -> Bool { Set(ix.map { seqs[$0].suit }).count == ix.count }
        func ranks(_ ix: [Int]) -> [Int] { ix.map { seqs[$0].rank }.sorted() }

        if n == 4 {
            let all = [0, 1, 2, 3]
            let r = ranks(all)
            if sameSuit(all) && Set(r).count == 1 { add("一色四同顺", 1); return }
            if sameSuit(all) && (r == [r[0], r[0] + 1, r[0] + 2, r[0] + 3] || r == [r[0], r[0] + 2, r[0] + 4, r[0] + 6]) {
                add("一色四步高", 1); return
            }
            if sameSuit(all) && r == [1, 1, 7, 7] && pair.suit == seqs[0].suit && pair.rank == 5 {
                add("一色双龙会", 1); return
            }
            // 三色双龙会：两门各有 123+789，第三门的 5 做将
            let s = Dictionary(grouping: all, by: { seqs[$0].suit })
            if s.count == 2 && s.values.allSatisfy({ ranks($0) == [1, 7] }) && pair.isNumbered
                && pair.rank == 5 && !s.keys.contains(pair.suit) {
                add("三色双龙会", 1); return
            }
        }
        // 三组合：挑最值钱的一个
        var bestTriple: (String, [Int])?
        func consider(_ name: String, _ ix: [Int]) {
            if bestTriple == nil || (gbValues[name] ?? 0) > (gbValues[bestTriple!.0] ?? 0) { bestTriple = (name, ix) }
        }
        if n >= 3 {
            for a in 0..<n { for b in (a + 1)..<n { for c in (b + 1)..<n {
                let ix = [a, b, c]
                let r = ranks(ix)
                if sameSuit(ix) {
                    if Set(r).count == 1 { consider("一色三同顺", ix) }
                    if r == [1, 4, 7] { consider("清龙", ix) }
                    if r[1] - r[0] == r[2] - r[1] && (r[1] - r[0] == 1 || r[1] - r[0] == 2) { consider("一色三步高", ix) }
                } else if diffSuits(ix) {
                    if Set(r).count == 1 { consider("三色三同顺", ix) }
                    if r == [1, 4, 7] { consider("花龙", ix) }
                    if r[1] - r[0] == 1 && r[2] - r[1] == 1 { consider("三色三步高", ix) }
                }
            } } }
        }
        if let (name, ix) = bestTriple {
            add(name, 1)
            used.formUnion(ix)
        }
        // 两两组合：每组顺子只参与一次
        let rest = (0..<n).filter { !used.contains($0) }
        var taken = Set<Int>()
        var pairs: [(String, Int, Int)] = []
        for i in 0..<rest.count { for j in (i + 1)..<rest.count {
            let a = seqs[rest[i]], b = seqs[rest[j]]
            if a.suit == b.suit {
                if a.rank == b.rank { pairs.append(("一般高", rest[i], rest[j])) }
                else if abs(a.rank - b.rank) == 3 { pairs.append(("连六", rest[i], rest[j])) }
                else if Set([a.rank, b.rank]) == [1, 7] { pairs.append(("老少副", rest[i], rest[j])) }
            } else if a.rank == b.rank {
                pairs.append(("喜相逢", rest[i], rest[j]))
            }
        }}
        for (name, i, j) in pairs where !taken.contains(i) && !taken.contains(j) {
            add(name, 1)
            taken.insert(i); taken.insert(j)
        }
    }

    // MARK: - 台湾十六张（计台）

    static func taiwan(_ ctx: WinContext, _ shape: WinShape) -> [FanItem] {
        var items: [FanItem] = []
        if ctx.heavenly { return [FanItem("天胡", 24)] }
        if ctx.earthly { return [FanItem("地胡", 16)] }
        guard case .standard(let d) = shape else { return [FanItem("胡", 0)] }
        let blocks = d.sets + ctx.melds.map(\.asBlock)
        let menqing = ctx.melds.allSatisfy(\.isConcealed)
        if ctx.isDealer { items.append(FanItem("庄家", 1)) }
        if menqing && ctx.selfDraw { items.append(FanItem("门清自摸", 3)) }
        else if menqing { items.append(FanItem("门清", 1)) }
        else if ctx.selfDraw { items.append(FanItem("自摸", 1)) }

        let f = flush(ctx)
        switch f {
        case .pure: items.append(FanItem("清一色", 8))
        case .mixed: items.append(FanItem("混一色", 4))
        case .honorsOnly: items.append(FanItem("字一色", 16))
        case .none: break
        }
        let tris = blocks.filter(\.isTripletOrKong)
        if tris.count == blocks.count { items.append(FanItem("碰碰胡", 4)) }
        if blocks.allSatisfy(\.isSequence) && ctx.flowers.isEmpty && !ctx.selfDraw && d.pair.isNumbered {
            items.append(FanItem("平胡", 2))
        }
        let dragons = tris.filter { $0.base.suit == .dragon }.count
        if dragons == 3 { items.append(FanItem("大三元", 8)) }
        else if dragons == 2 && d.pair.suit == .dragon { items.append(FanItem("小三元", 4)) }
        else if dragons > 0 { items.append(FanItem(dragons > 1 ? "三元牌 ×\(dragons)" : "三元牌", dragons)) }
        let winds = tris.filter { $0.base.suit == .wind }
        if winds.count == 4 { items.append(FanItem("大四喜", 16)) }
        else if winds.count == 3 && d.pair.suit == .wind { items.append(FanItem("小四喜", 8)) }
        else {
            if winds.contains(where: { $0.base == ctx.roundWind }) { items.append(FanItem("圈风", 1)) }
            if winds.contains(where: { $0.base == ctx.seatWind }) { items.append(FanItem("门风", 1)) }
        }
        // 暗刻
        let concealedT = d.sets.filter(\.isTripletOrKong).filter { b in
            ctx.selfDraw || b.base != ctx.winningTile || d.pair == ctx.winningTile
        }.count + ctx.melds.filter(\.isConcealed).count
        if concealedT >= 5 { items.append(FanItem("五暗刻", 8)) }
        else if concealedT == 4 { items.append(FanItem("四暗刻", 5)) }
        else if concealedT == 3 { items.append(FanItem("三暗刻", 2)) }
        if ctx.melds.count == 5 && ctx.melds.allSatisfy({ !$0.isConcealed }) && !ctx.selfDraw {
            items.append(FanItem("全求人", 2))
        }
        // 花
        let seatIdx = ctx.seatWind.rank
        let own = ctx.flowers.filter { ($0.rank - 1) % 4 + 1 == seatIdx }.count
        if own > 0 { items.append(FanItem(own > 1 ? "正花 ×\(own)" : "正花", own)) }
        if ctx.flowers.filter({ $0.rank <= 4 }).count == 4 { items.append(FanItem("花杠（春夏秋冬）", 2)) }
        if ctx.flowers.filter({ $0.rank > 4 }).count == 4 { items.append(FanItem("花杠（梅兰竹菊）", 2)) }
        // 独听
        let seqs = d.sets.filter(\.isSequence).map(\.base)
        if let w = singleWaitKind(ctx, pair: d.pair, seqs: seqs) {
            items.append(FanItem(w == "单钓将" ? "单吊" : w == "嵌张" ? "中洞" : "边张", 1))
        }
        if ctx.lastTile { items.append(FanItem(ctx.selfDraw ? "海底捞月" : "河底捞鱼", 1)) }
        if ctx.kongReplacement { items.append(FanItem("杠上开花", 1)) }
        if ctx.robKong { items.append(FanItem("抢杠", 1)) }
        if items.isEmpty { items.append(FanItem("屁胡", 0)) }
        return items
    }
}
