import SwiftUI
import MahjongCore

/// 玩法大厅：每种玩法一张牌；没做好的扣着。
struct PlayPanel: View {
    var onStart: (RuleSet) -> Void
    var onClose: () -> Void
    @State private var picked: RuleSet?
    private let upcoming = ["日本立直", "上海敲麻", "武汉红中杠", "长沙麻将", "杭州麻将", "东北麻将", "福州麻将", "贵阳捉鸡"]
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    static func color(_ v: VariantID) -> Color {
        switch v {
        case .sichuanBloodBattle, .hongzhong112, .guobiao: return Paint.red
        case .guangdongTuidao136, .guangdong100, .cantoneseJiPing: return Paint.green
        default: return Paint.ink
        }
    }

    var body: some View {
        TablePanel(title: picked == nil ? "lobby" : "options", titleText: picked == nil ? "玩法大厅" : "开桌", onClose: { if picked == nil { onClose() } else { picked = nil } }) {
            if let r = picked {
                OptionsView(rules: r, onBack: { picked = nil }) { RuleOptions.save($0); onStart($0) }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: cols, spacing: 12) {
                        ForEach(RuleSet.allPresets, id: \.variant) { r in
                            Button { picked = RuleOptions.apply(to: r) } label: { card(r) }
                                .buttonStyle(TileButtonStyle(depth: 8, radius: 12))
                                .accessibilityLabel("\(r.name)，\(r.region)，\(r.summary)")
                        }
                    }
                    .padding(.top, 4)
                    Text("还扣着的牌，做好一张翻一张").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.75)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
                    LazyVGrid(columns: cols, spacing: 12) {
                        ForEach(upcoming, id: \.self) { n in
                            Text(n).font(.system(size: 14, weight: .bold)).foregroundStyle(Paint.ink.opacity(0.45)).frame(maxWidth: .infinity, minHeight: 44)
                                .modifier(TileShape(depth: 6, radius: 10, face: Color(red: 0.80, green: 0.80, blue: 0.76), edge: Color(red: 0.58, green: 0.57, blue: 0.53)))
                                .accessibilityLabel("\(n)，筹备中")
                        }
                    }
                    .padding(.bottom, 18)
                }
                .padding(.horizontal, 18)
            }
        }
        .animation(.easeOut(duration: 0.22), value: picked)
    }

    private func card(_ r: RuleSet) -> some View {
        VStack(spacing: 6) {
            Word(name: r.variant.rawValue, height: 34, color: Self.color(r.variant))
            Text(r.region).font(.system(size: 12, weight: .bold)).foregroundStyle(Paint.ink.opacity(0.75)).lineLimit(1)
            Text(feature(r)).font(.system(size: 11, weight: .medium)).foregroundStyle(Paint.ink.opacity(0.62)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 100)
    }
    private func feature(_ r: RuleSet) -> String {
        let k = r.bloodBattle ? "血战到底" : r.wildcard != .none ? "红中癞子" : r.minFan > 0 ? "\(r.minFan) 番起胡" : r.allowChi ? "可吃碰杠" : "不能吃"
        return "\(r.tileSet.tileCount) 张 · \(k)"
    }
}

/// 每种玩法记住上次的开局设置。
enum RuleOptions {
    static func apply(to base: RuleSet) -> RuleSet {
        var r = base
        let d = UserDefaults.standard, k = "rule.\(base.variant.rawValue)."
        if base.supportsHorses, let n = d.object(forKey: k + "horses") as? Int {
            r.horseAllHit = n == 1
            r.horseCount = n
        }
        if let b = d.object(forKey: k + "base") as? Int { r.baseScore = b }
        return r
    }
    static func save(_ r: RuleSet) {
        let d = UserDefaults.standard, k = "rule.\(r.variant.rawValue)."
        if r.supportsHorses { d.set(r.horseAllHit ? 1 : r.horseCount, forKey: k + "horses") }
        d.set(r.baseScore, forKey: k + "base")
    }
}

struct OptionsView: View {
    @State var rules: RuleSet
    var onBack: () -> Void
    var onStart: (RuleSet) -> Void

    private var horses: Binding<Int> {
        Binding(get: { rules.horseAllHit ? 1 : rules.horseCount }, set: { rules.horseAllHit = $0 == 1; rules.horseCount = $0 })
    }
    private var bases: [Int] { let b = RuleSet.preset(rules.variant).baseScore; return [b, b * 2, b * 5, b * 10] }

    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            VStack(spacing: 10) {
                Word(name: rules.variant.rawValue, height: 40, color: PlayPanel.color(rules.variant))
                Text(rules.region).font(.system(size: 13, weight: .bold)).foregroundStyle(Paint.ink.opacity(0.75))
                Text(rules.summary).font(.system(size: 12)).foregroundStyle(Paint.ink.opacity(0.7)).multilineTextAlignment(.center)
            }
            .padding(14).frame(width: 215).frame(minHeight: 170)
            .modifier(TileShape(depth: 10, radius: 14))
            VStack(alignment: .leading, spacing: 14) {
                if rules.supportsHorses {
                    row("抓马") { TileChoice(options: [(0, "不抓"), (2, "2"), (4, "4"), (6, "6"), (8, "8"), (1, "一码全中")], pick: horses) }
                    Text(horseHelp).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8)).padding(.leading, 60)
                }
                row("底分") { TileChoice(options: bases.map { ($0, "\($0)") }, pick: $rules.baseScore) }
                Text("积分只用来记胜负，不能充值，也不能兑换。").font(.system(size: 12)).foregroundStyle(.white.opacity(0.8)).padding(.leading, 60)
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    Spacer()
                    Button(action: onBack) { Text("换个玩法").font(.system(size: 16, weight: .bold)).foregroundStyle(Paint.ink).frame(width: 116, height: 44) }.buttonStyle(.tile)
                    Button { onStart(rules) } label: { Text("入座开打").font(.system(size: 18, weight: .black)).foregroundStyle(.white).frame(width: 150, height: 44) }.buttonStyle(.redTile)
                }
            }
        }
        .padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 14)
    }
    private func row<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 14) { Text(t).font(.system(size: 16, weight: .heavy)).frame(width: 46, alignment: .leading); c() }
    }
    private var horseHelp: String {
        if rules.horseAllHit { return "胡牌后抓 1 张，几点就算中几马，字牌算 10。得分 ×（1 + 中马数）" }
        if rules.horseCount == 0 { return "胡牌后直接结算。" }
        return rules.scoring == .hongzhong ? "胡牌后抓 \(rules.horseCount) 张，1、5、9 和红中算中。得分 ×（1 + 中马数）"
                                           : "胡牌后抓 \(rules.horseCount) 张，从庄家数起数到赢家算中。得分 ×（1 + 中马数）"
    }
}

/// 联机还没做好，老实说清楚，先让人知道会是什么样。
struct OnlinePanel: View {
    var onClose: () -> Void
    var onPractice: () -> Void
    var body: some View {
        TablePanel(title: "online", titleText: "好友同桌", onClose: onClose) {
            VStack(spacing: 18) {
                HStack(spacing: 18) {
                    ForEach(0..<4, id: \.self) { i in
                        VStack(spacing: 8) {
                            Group {
                                if i == 0 { Text(String(Pref.nickname.prefix(1))).font(.system(size: 40, weight: .black)).foregroundStyle(Paint.red) }
                                else { Image(systemName: "plus").font(.system(size: 26, weight: .bold)).foregroundStyle(Paint.ink.opacity(0.28)) }
                            }
                            .frame(width: 78, height: 100)
                            .modifier(TileShape(depth: 8, radius: 12, face: i == 0 ? Paint.tile : Color(red: 0.80, green: 0.80, blue: 0.76), edge: i == 0 ? Paint.tileEdge : Color(red: 0.58, green: 0.57, blue: 0.53)))
                            Text(i == 0 ? Pref.nickname : "空位").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(i == 0 ? 1 : 0.65))
                        }
                    }
                }
                VStack(spacing: 6) {
                    Text("联机还在做，暂时不能用").font(.system(size: 18, weight: .heavy))
                    Text("做好以后，把这三个位子换成你的朋友，同一张桌子、同一副牌。").font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
                }
                Button(action: onPractice) { Text("先跟王叔他们练练手").font(.system(size: 16, weight: .black)).foregroundStyle(.white).padding(.horizontal, 24).frame(height: 44) }.buttonStyle(.redTile)
            }
        }
    }
}

struct RecordPanel: View {
    var onClose: () -> Void
    private let r = PlayerRecord.shared
    @State private var asking = false
    var body: some View {
        TablePanel(title: "record", titleText: "战绩", onClose: onClose) {
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 10) {
                    let items: [(String, String)] = [("局数", "\(r.hands)"), ("胡牌率", r.winRate), ("自摸", "\(r.selfDraws)"), ("最大番", "\(r.bestFan)"), ("单局最高", "+\(r.best)"), ("称号", r.title)]
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(items, id: \.0) { i in
                            VStack(spacing: 2) {
                                Text(i.1).font(.system(size: 20, weight: .black, design: .rounded)).foregroundStyle(Paint.red).lineLimit(1).minimumScaleFactor(0.6)
                                Text(i.0).font(.system(size: 12, weight: .semibold)).foregroundStyle(Paint.ink.opacity(0.75))
                            }
                            .frame(maxWidth: .infinity, minHeight: 56).modifier(TileShape(depth: 5, radius: 9))
                        }
                    }
                    if r.hands > 0 { Button("清空战绩") { asking = true }.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).frame(minHeight: 36) }
                }
                .frame(width: 250)
                if r.recent.isEmpty {
                    VStack(spacing: 8) {
                        Text("还没有战绩").font(.system(size: 18, weight: .heavy))
                        Text("自己动手打完一局就会记在这里，托管的不算。").font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(r.recent) { h in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(RuleSet.preset(h.variant).name).font(.system(size: 15, weight: .bold))
                                        Text(h.date, format: .dateTime.month().day().hour().minute()).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                                    }
                                    Spacer()
                                    Text(h.draw ? "流局" : h.won ? (h.selfDraw ? "自摸" : "胡牌") + (h.fan > 0 ? " \(h.fan) 番" : "") : "没胡").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                                    Text(h.delta > 0 ? "+\(h.delta)" : "\(h.delta)").font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundStyle(h.delta > 0 ? Paint.lamp : .white).frame(width: 74, alignment: .trailing)
                                }
                                .padding(.vertical, 8)
                                Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 10)
        }
        .alert("清空战绩？", isPresented: $asking) {
            Button("清空", role: .destructive) { r.clear() }
            Button("取消", role: .cancel) {}
        } message: { Text("局数、胡牌率和最近记录都会删掉，找不回来。") }
    }
}

struct RulesPanel: View {
    var onClose: () -> Void
    @State private var pick: VariantID = Pref.lastVariant ?? .sichuanBloodBattle
    var body: some View {
        TablePanel(title: "rules", titleText: "规则", onClose: onClose) {
            HStack(alignment: .top, spacing: 18) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 7) {
                        ForEach(RuleSet.allPresets, id: \.variant) { r in
                            let on = r.variant == pick
                            Button { pick = r.variant } label: { Text(r.name).font(.system(size: 14, weight: .bold)).foregroundStyle(on ? .white : Paint.ink).frame(width: 138, height: 36) }
                                .buttonStyle(TileButtonStyle(depth: 4, radius: 8, face: on ? Paint.red : Paint.tile, edge: on ? Color(red: 0.44, green: 0.04, blue: 0.10) : Paint.tileEdge))
                        }
                    }
                    .padding(.horizontal, 4).padding(.bottom, 14)
                }
                .frame(width: 150)
                ScrollView(.vertical, showsIndicators: false) {
                    let r = RuleSet.preset(pick)
                    VStack(alignment: .leading, spacing: 9) {
                        Text(r.name).font(.system(size: 22, weight: .black))
                        Text("\(r.region) · \(r.summary)").font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
                        ForEach(lines(r), id: \.0) { l in
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Text(l.0).font(.system(size: 14, weight: .heavy)).foregroundStyle(Paint.lamp).frame(width: 44, alignment: .leading)
                                Text(l.1).font(.system(size: 14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 14)
                }
                .id(pick)
            }
            .padding(.horizontal, 16)
        }
    }
    private func lines(_ r: RuleSet) -> [(String, String)] {
        var o: [(String, String)] = [("用牌", "\(r.tileSet.tileCount) 张，每人起手 \(r.handSize) 张，庄家多摸一张先打。")]
        o.append(("吃碰", (r.allowChi ? "上家打的牌可以吃，谁打的都能碰、能杠。" : "不能吃，只能碰和杠。")))
        o.append(("胡牌", (r.allowDiscardWin ? "自摸、点炮都能胡" : "只能自摸") + (r.allowRobKong ? "，可以抢杠" : "") + (r.sevenPairs ? "，七对算胡" : "") + (r.thirteenOrphans ? "，十三幺算胡" : "") + "。"))
        if r.minFan > 0 { o.append(("起胡", "至少 \(r.minFan) 番才能胡。")) }
        if r.fanCap > 0 { o.append(("封顶", "最多算 \(r.fanCap) 番。")) }
        if r.exchangeThree { o.append(("换张", "开局每人选三张同花色的牌换出去。")) }
        if r.requireMissingSuit { o.append(("定缺", "先选一门不要的花色，打完这门才能胡。")) }
        if r.bloodBattle { o.append(("血战", "一家胡了其余三家接着打，直到三家都胡或者牌摸完。")) }
        if r.wildcard != .none { o.append(("癞子", "红中是癞子，能当任何一张牌用。")) }
        if r.flowersAsBonus { o.append(("花牌", "摸到花牌亮出来，再从牌墙尾补一张。")) }
        if r.supportsHorses { o.append(("抓马", (r.scoring == .hongzhong ? "胡了以后抓牌，1、5、9 和红中算中马。" : "胡了以后抓牌，从庄家数起数到赢家算中马。") + "每中一马多收一份，张数开桌前自己定。")) }
        return o
    }
}
