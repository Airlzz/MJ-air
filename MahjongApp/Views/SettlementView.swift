import SwiftUI
import MahjongCore

/// 结算：这一局怎么赢的、怎么输的；随时可以翻到总账。
struct SettlementView: View {
    let controller: GameController
    let result: HandResult
    var onExit: () -> Void
    @State private var tab = 0

    var body: some View {
        ReportFrame(title: result.isExhaustiveDraw ? "流局" : "第 \(controller.handNumber) 局", sub: controller.rules.variant.short + (controller.rounds > 0 ? " · 还剩 \(controller.roundsLeft ?? 0) 局" : ""), tabs: ["本局", "总账", "参数"], tab: $tab) {
            switch tab {
            case 0: HandReport(names: controller.names, rules: controller.rules, result: result, flows: controller.log.hands.last?.flows ?? [], wild: controller.game.wildKind, scores: controller.scores)
            case 1: LedgerView(log: controller.log, names: controller.names)
            default: ParameterList(rules: controller.rules, rounds: controller.rounds)
            }
        } footer: {
            Button(action: onExit) { Text("离桌").font(.system(size: 16, weight: .bold)).padding(.horizontal, 22).frame(height: 48) }.buttonStyle(FlatButtonStyle(fill: Flat.card, radius: 24))
            Spacer(minLength: 0)
            if let left = controller.roundsLeft, left <= 1, controller.ballot == nil {
                Text(left == 1 ? "还剩最后一局" : "打满了，还想接着打？").font(.system(size: 14, weight: .semibold)).foregroundStyle(Flat.sub)
                ForEach([1, 4, 8], id: \.self) { n in
                    Button { controller.propose(.extend(n)) } label: { Text("加 \(n) 局").font(.system(size: 15, weight: .bold)).padding(.horizontal, 14).frame(height: 48) }.buttonStyle(FlatButtonStyle(fill: Flat.card, fg: Flat.green, radius: 24))
                }
            }
            Button { controller.nextHand() } label: { Text(controller.roundsLeft == 0 ? "看总账" : "下一局").font(.system(size: 18, weight: .black)).padding(.horizontal, 34).frame(height: 48) }.buttonStyle(FlatButtonStyle(fill: Flat.green, fg: .white, radius: 24))
        }
    }
}

/// 一场打完。
struct MatchOverView: View {
    let controller: GameController
    let log: MatchLog
    let reason: String
    var onHome: () -> Void
    var onAgain: () -> Void
    @State private var tab = 0
    var body: some View {
        ReportFrame(title: "总结算", sub: "\(reason) · \(controller.rules.variant.short)", tabs: ["排名", "明细", "参数"], tab: $tab) {
            switch tab {
            case 0: RankView(log: log, names: controller.names, online: controller.link != nil)
            case 1: LedgerView(log: log, names: controller.names)
            default: ParameterList(rules: controller.rules, rounds: controller.rounds)
            }
        } footer: {
            Button(action: onHome) { Text("回主页").font(.system(size: 16, weight: .bold)).padding(.horizontal, 26).frame(height: 48) }.buttonStyle(FlatButtonStyle(fill: Flat.card, radius: 24))
            Spacer(minLength: 0)
            Button(action: onAgain) { Text(controller.link == nil ? "再来一场" : "回房间").font(.system(size: 18, weight: .black)).padding(.horizontal, 34).frame(height: 48) }.buttonStyle(FlatButtonStyle(fill: Flat.green, fg: .white, radius: 24))
        }
    }
}

/// 结算表的外框：一张白纸，左上标题，右上切换，底下按钮。
struct ReportFrame<C: View, F: View>: View {
    let title, sub: String
    let tabs: [String]
    @Binding var tab: Int
    @ViewBuilder var content: C
    @ViewBuilder var footer: F
    var body: some View {
        ZStack {
            Color.black.opacity(0.42).padding(-400).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title).font(.system(size: 26, weight: .black)).accessibilityAddTraits(.isHeader)
                    Text(sub).font(.system(size: 14, weight: .semibold)).foregroundStyle(Flat.sub).lineLimit(1)
                    Spacer()
                    Choice(options: Array(tabs.enumerated()).map { ($0.offset, $0.element) }, pick: $tab)
                }
                .padding(.horizontal, 22).padding(.top, 14).padding(.bottom, 10)
                ScrollView(.vertical, showsIndicators: false) { content.padding(.horizontal, 22).padding(.bottom, 12) }.id(tab)
                HStack(spacing: 10) { footer }.padding(.horizontal, 22).padding(.vertical, 10)
            }
            .foregroundStyle(Flat.ink)
            .frame(maxWidth: 740, maxHeight: 356)
            .background(Flat.paper)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 26, y: 8)
            .environment(\.colorScheme, .light)
            .padding(.vertical, 6)
        }
    }
}

func signed(_ n: Int) -> String { n > 0 ? "+\(n)" : "\(n)" }
func tone(_ n: Int) -> Color { n > 0 ? Flat.red : n < 0 ? Flat.green : Flat.sub }

// MARK: - 本局

struct HandReport: View {
    let names: [String], rules: RuleSet, result: HandResult, flows: [HandEntry.Flow], wild: TileKind?, scores: [Int]

    private var bird: Bool { rules.scoring == .changsha }
    /// 各地叫法：番、台、分、份。
    private var unit: String {
        switch rules.scoring {
        case .taiwan: return "台"
        case .fuzhou, .guiyang: return "分"
        case .changsha: return "份"
        default: return "番"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            verdict
            ForEach(result.wins) { w in win(w) }
            others
            sheet
            if !result.notes.isEmpty { Text(result.notes.joined(separator: " · ")).font(.system(size: 13, weight: .medium)).foregroundStyle(Flat.sub) }
        }
    }

    /// 一句话说清楚你这局怎么赢的、怎么输的。
    private var verdict: some View {
        let d = result.deltas[0]
        var why: [String] = []
        for w in result.wins {
            let what = w.evaluation.items.filter { $0.fan > 0 }.max { $0.fan < $1.fan }?.name ?? w.evaluation.items.first?.name ?? "平胡"
            if w.seat == 0 { why.append(w.isSelfDraw ? "你自摸\(what)，三家都付" : "你胡了 \(names[w.fromSeat ?? 0]) 打的牌，\(what)") }
            else if w.fromSeat == 0 { why.append(w.isRobKong ? "你开杠被 \(names[w.seat]) 抢了" : "你点炮给 \(names[w.seat])，\(what)") }
            else if w.isSelfDraw { why.append("\(names[w.seat]) 自摸\(what)") }
            else { why.append("\(names[w.fromSeat ?? 0]) 点炮给 \(names[w.seat])，跟你没关系") }
        }
        for f in flows where !f.reason.contains("自摸") && !f.reason.contains("胡") && f.deltas[0] != 0 { why.append("\(f.reason) \(signed(f.deltas[0]))") }
        if why.isEmpty { why = ["没人胡牌，牌摸完了"] }
        return HStack(alignment: .center, spacing: 16) {
            Text(signed(d)).font(.system(size: 44, weight: .black)).monospacedDigit().foregroundStyle(tone(d)).minimumScaleFactor(0.6).lineLimit(1)
            Text(why.joined(separator: "；") + "。").font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func total(_ w: WinRecord) -> String {
        let e = w.evaluation
        switch rules.scoring {
        case .riichi: return [Riichi.limitName(fan: e.totalFan, fu: e.fu), "\(e.totalFan) 番 \(e.fu) 符"].compactMap { $0 }.joined(separator: " · ")
        case .shanghai, .fuzhou, .guiyang, .wuxi: return "\(e.pointsPerPayer) 分"
        default: return e.totalFan > e.cappedFan ? "\(e.totalFan) \(unit)，封顶 \(e.cappedFan)" : "\(e.cappedFan) \(unit)"
        }
    }

    private func win(_ w: WinRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(names[w.seat]).font(.system(size: 17, weight: .black))
                Text(w.isRobKong ? "抢 \(names[w.fromSeat ?? 0]) 的杠" : w.isSelfDraw ? "自摸" : "胡 \(names[w.fromSeat ?? 0]) 的牌").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 3).background(Capsule().fill(w.isSelfDraw ? Flat.red : Flat.blue))
                Spacer()
                Text(total(w)).font(.system(size: 16, weight: .black)).foregroundStyle(Flat.red)
            }
            HStack(spacing: 1.5) {
                ForEach(w.melds) { m in HStack(spacing: 0) { ForEach(m.tiles) { t in face(t.kind) } }.padding(.trailing, 5) }
                ForEach(w.concealed.filter { $0.id != w.tile.id }.sortedForHand(wildcard: wild)) { t in face(t.kind) }
                face(w.tile.kind).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Flat.red, lineWidth: 2)).padding(.leading, 6)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(Array(w.evaluation.items.enumerated()), id: \.offset) { _, i in
                    HStack(spacing: 5) { Text(i.name).lineLimit(1); if i.fan > 0 { Text("\(i.fan)\(unit)").foregroundStyle(Flat.red) } }
                        .font(.system(size: 13, weight: .bold)).padding(.horizontal, 9).frame(height: 26).background(Capsule().fill(Flat.ink.opacity(0.06)))
                }
            }
            if !w.horses.isEmpty {
                HStack(spacing: 4) {
                    Text(bird ? "扎鸟" : "抓马").font(.system(size: 13, weight: .heavy)).padding(.trailing, 4)
                    let hit = Set(w.horseHits.map(\.id))
                    ForEach(w.horses) { t in face(t.kind).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Flat.red, lineWidth: hit.contains(t.id) ? 2 : 0)).opacity(hit.contains(t.id) ? 1 : 0.4) }
                    Text(w.horsePoints > 0 ? "中 \(w.horsePoints) 个" + (bird ? "，那份翻倍" : "，加底 1，得分 ×\(w.horsePoints + 1)") : "一个没中").font(.system(size: 13, weight: .semibold)).foregroundStyle(Flat.sub).padding(.leading, 6)
                }
            }
        }
        .padding(12).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Flat.card))
    }
    /// 没胡的人亮出来的牌。扣着没亮的不列。
    @ViewBuilder private var others: some View {
        let open = (0..<4).filter { s in !result.wins.contains { $0.seat == s } && s != 0 && rules.seatsToShow(draw: result.isExhaustiveDraw, tenpai: []).contains(s) && !result.finalHands[s].contains { $0.kind.isHidden } }
        if !open.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(open, id: \.self) { s in
                    HStack(spacing: 1.5) {
                        Text(names[s]).font(.system(size: 14, weight: .heavy)).lineLimit(1).frame(width: 64, alignment: .leading)
                        ForEach(result.finalMelds[s]) { m in HStack(spacing: 0) { ForEach(m.tiles) { t in face(t.kind) } }.padding(.trailing, 5) }
                        ForEach(result.finalHands[s].sortedForHand(wildcard: wild)) { t in face(t.kind) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Flat.card))
        }
    }
    private func face(_ k: TileKind) -> some View {
        Image(uiImage: TileFaceRenderer.uiImage(k)).resizable().frame(width: 25, height: 34).clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Flat.ink.opacity(0.14), lineWidth: 0.7))
    }

    /// 分是怎么走的：一行一笔，最后合计。
    private var sheet: some View {
        VStack(spacing: 0) {
            row("项目", names, head: true)
            ForEach(Array(flows.enumerated()), id: \.offset) { _, f in Divider(); row(f.reason, f.deltas.map(signed), colors: f.deltas.map(tone)) }
            Divider()
            row("本局", result.deltas.map(signed), colors: result.deltas.map(tone), bold: true)
            Divider()
            row("累计", scores.map(signed), colors: scores.map(tone), bold: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Flat.card))
    }
    private func row(_ t: String, _ v: [String], colors: [Color]? = nil, head: Bool = false, bold: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(t).frame(maxWidth: .infinity, alignment: .leading).lineLimit(1).minimumScaleFactor(0.75)
            ForEach(0..<4, id: \.self) { s in Text(v.indices.contains(s) ? v[s] : "").monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(colors?[s] ?? (head ? Flat.sub : Flat.ink)).frame(width: 92, alignment: .trailing) }
        }
        .font(.system(size: head ? 13 : 15, weight: bold ? .black : head ? .semibold : .bold)).foregroundStyle(head ? Flat.sub : Flat.ink).frame(height: head ? 30 : 34)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 总账

/// 每个人一列，数据一项一行。
struct LedgerView: View {
    let log: MatchLog
    let names: [String]
    var body: some View {
        let t = log.tallies, n = max(1, log.hands.count)
        func pct(_ a: Int, _ b: Int) -> String { b == 0 ? "–" : "\(Int((Double(a) / Double(b) * 100).rounded()))%" }
        let rows: [(String, [String])] = [
            ("胡牌", t.map { "\($0.wins) 次" }), ("胡牌率", t.map { pct($0.wins, n) }), ("自摸", t.map { "\($0.selfDraws) 次" }), ("点炮", t.map { "\($0.dealIns) 次" }), ("点炮率", t.map { pct($0.dealIns, n) }),
            ("开杠", t.map { $0.concealedKongs > 0 ? "\($0.kongs) 次（暗 \($0.concealedKongs)）" : "\($0.kongs) 次" }), ("吃碰", t.map { "\($0.calls) 次" }),
            ("胡牌得分", t.map { signed($0.byWin) }), ("杠分", t.map { signed($0.byKong) }), ("其他", t.map { signed($0.byOther) }),
            ("最大一把", t.map { $0.wins == 0 ? "–" : $0.bestFan > 0 ? "\($0.bestName) \($0.bestFan)番" : $0.bestName }), ("单局最多赢", t.map { $0.bestGain > 0 ? "+\($0.bestGain)" : "–" }), ("单局最多输", t.map { $0.worstLoss < 0 ? "\($0.worstLoss)" : "–" }),
        ]
        return VStack(alignment: .leading, spacing: 12) {
            Curve(log: log, names: names)
            VStack(spacing: 0) {
                line("共 \(log.hands.count) 局", names, head: true)
                ForEach(rows, id: \.0) { r in Divider(); line(r.0, r.1) }
            }
            .padding(.horizontal, 14).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Flat.card))
            VStack(spacing: 0) {
                line("每局得分", names, head: true)
                ForEach(log.hands) { h in
                    Divider()
                    VStack(alignment: .leading, spacing: 0) {
                        line("第 \(h.number) 局", h.deltas.map(signed), colors: h.deltas.map(tone))
                        Text(story(h)).font(.system(size: 12, weight: .medium)).foregroundStyle(Flat.sub).lineLimit(1).padding(.bottom, 7)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Flat.card))
        }
    }
    private func story(_ h: HandEntry) -> String {
        if h.wins.isEmpty { return "\(names[h.dealer]) 坐庄，流局" }
        return "\(names[h.dealer]) 坐庄。" + h.wins.map { w in
            (w.from == nil ? "\(names[w.seat]) 自摸" : "\(names[w.from!]) 点炮给 \(names[w.seat])") + " " + w.names.prefix(3).joined(separator: "、") + (w.fan > 0 ? " \(w.fan)番" : "") + (w.horses > 0 ? " 中 \(w.horses) 马" : "")
        }.joined(separator: "；")
    }
    private func line(_ t: String, _ v: [String], colors: [Color]? = nil, head: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(t).frame(width: 96, alignment: .leading)
            ForEach(0..<4, id: \.self) { s in Text(v[s]).monospacedDigit().foregroundStyle(colors?[s] ?? (head ? Flat.sub : Flat.ink)).frame(maxWidth: .infinity, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.6) }
        }
        .font(.system(size: head ? 13 : 14, weight: head ? .semibold : .bold)).foregroundStyle(head ? Flat.sub : Flat.ink.opacity(0.78)).frame(height: 32)
        .accessibilityElement(children: .combine)
    }
}

/// 四个人的分数走势。
struct Curve: View {
    let log: MatchLog
    let names: [String]
    static let colors = [Flat.blue, Flat.red, Flat.green, Color(red: 0.80, green: 0.52, blue: 0.08)]
    private var curves: [[Int]] { (0..<4).map { log.curve($0) } }
    private var spoken: String {
        let c = curves
        return "分数走势，现在 " + (0..<4).map { (s: Int) -> String in "\(names[s]) \(c[s].last ?? 0)" }.joined(separator: "，")
    }
    var body: some View {
        let c = curves, all = c.flatMap { $0 }, lo: Int = all.min() ?? 0, hi: Int = all.max() ?? 1
        VStack(alignment: .leading, spacing: 8) {
            legend
            HStack(spacing: 8) {
                VStack { Text("\(hi)"); Spacer(); Text("\(lo)") }.font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Flat.sub)
                GeometryReader { g in lines(c, lo, hi, g.size) }.padding(.vertical, 5)
            }
            .frame(height: 92)
        }
        .padding(14).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Flat.card))
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken)
    }
    private var legend: some View {
        HStack(spacing: 14) {
            Text("分数走势").font(.system(size: 15, weight: .heavy))
            Spacer()
            ForEach(0..<4, id: \.self) { s in
                HStack(spacing: 5) { Circle().fill(Self.colors[s]).frame(width: 9, height: 9); Text(names[s]).font(.system(size: 13, weight: .bold)).lineLimit(1) }
            }
        }
    }
    private func point(_ i: Int, _ v: Int, _ lo: Int, _ hi: Int, _ size: CGSize) -> CGPoint {
        let n = CGFloat(max(1, log.hands.count)), k = CGFloat(v - lo) / CGFloat(max(1, hi - lo))
        return CGPoint(x: size.width * CGFloat(i) / n, y: size.height * (1 - k))
    }
    private func path(_ v: [Int], _ lo: Int, _ hi: Int, _ size: CGSize) -> Path {
        var p = Path()
        p.addLines(v.enumerated().map { point($0.offset, $0.element, lo, hi, size) })
        return p
    }
    @ViewBuilder private func lines(_ c: [[Int]], _ lo: Int, _ hi: Int, _ size: CGSize) -> some View {
        let y = point(0, log.start, lo, hi, size).y
        Path { p in p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)) }.stroke(Flat.ink.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        ForEach([1, 2, 3, 0], id: \.self) { s in
            path(c[s], lo, hi, size).stroke(Self.colors[s], style: StrokeStyle(lineWidth: s == 0 ? 3.5 : 2, lineCap: .round, lineJoin: .round))
            Circle().fill(Self.colors[s]).frame(width: 8, height: 8).position(point(c[s].count - 1, c[s].last ?? 0, lo, hi, size))
        }
    }
}

/// 一场的名次。
struct RankView: View {
    let log: MatchLog
    let names: [String]
    let online: Bool
    var body: some View {
        let total = log.totals, order = (0..<4).sorted { total[$0] > total[$1] }, t = log.tallies
        VStack(alignment: .leading, spacing: 6) {
            ForEach(order, id: \.self) { s in
                let k = total.filter { $0 > total[s] }.count          // 分一样就并列
                HStack(spacing: 14) {
                    Text("\(k + 1)").font(.system(size: 30, weight: .black)).monospacedDigit().foregroundStyle(k == 0 ? Flat.red : Flat.ink.opacity(0.35)).frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(names[s]).font(.system(size: 17, weight: .black)).lineLimit(1)
                        Text(line(s)).font(.system(size: 13, weight: .medium)).foregroundStyle(Flat.sub).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 8)
                    if let m = medal(s) { Text(m).font(.system(size: 12, weight: .bold)).foregroundStyle(Flat.blue).padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(Flat.blue.opacity(0.1))) }
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(signed(total[s] - log.start)).font(.system(size: 24, weight: .black)).monospacedDigit().foregroundStyle(tone(total[s] - log.start))
                    }
                }
                .padding(.horizontal, 16).frame(height: 47).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Flat.card).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Flat.blue, lineWidth: s == 0 ? 2 : 0)))
                .accessibilityElement(children: .combine)
            }
            if log.hands.isEmpty { Text("一局都没打完，没有账可算。").font(.system(size: 14, weight: .semibold)).foregroundStyle(Flat.sub) } else { Curve(log: log, names: names) }
            let _ = t
        }
    }
    private func line(_ s: Int) -> String {
        let t = log.tallies[s]
        return "胡 \(t.wins) 次（自摸 \(t.selfDraws)），点炮 \(t.dealIns) 次，杠 \(t.kongs) 次" + (t.wins > 0 ? "，最大\(t.bestName)" : "")
    }
    private func medal(_ s: Int) -> String? {
        let t = log.tallies
        if t[s].dealIns > 0, t[s].dealIns == t.map(\.dealIns).max(), t.filter({ $0.dealIns == t[s].dealIns }).count == 1 { return "点炮最多" }
        if t[s].selfDraws > 0, t[s].selfDraws == t.map(\.selfDraws).max(), t.filter({ $0.selfDraws == t[s].selfDraws }).count == 1 { return "自摸最多" }
        if t[s].kongs > 0, t[s].kongs == t.map(\.kongs).max(), t.filter({ $0.kongs == t[s].kongs }).count == 1 { return "杠最多" }
        return nil
    }
}

struct ParameterList: View {
    let rules: RuleSet
    var rounds: Int?
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(rules.parameters, id: \.0) { p in
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.0).font(.system(size: 13, weight: .semibold)).foregroundStyle(Flat.sub)
                    Text(p.0 == "局数" && (rounds ?? 0) > 0 ? "\(rounds!) 局" : p.1).font(.system(size: 18, weight: .black)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(14).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Flat.card))
                .accessibilityElement(children: .combine)
            }
        }
    }
}
