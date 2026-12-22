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
        case .sichuanBloodBattle, .hongzhong112, .guobiao: return Flat.red
        case .guangdongTuidao136, .guangdong100, .cantoneseJiPing: return Flat.green
        default: return Flat.blue
        }
    }
    static func feature(_ r: RuleSet) -> String {
        let k = r.bloodBattle ? "血战到底" : r.wildcard != .none ? "红中癞子" : r.minFan > 0 ? "\(r.minFan) 番起胡" : r.allowChi ? "可吃碰杠" : "不能吃"
        return "\(r.tileSet.tileCount) 张 · \(k)"
    }

    var body: some View {
        Sheet(title: picked?.variant.short ?? "全部玩法", back: picked != nil, onClose: { if picked == nil { onClose() } else { picked = nil } }) {
            if let r = picked {
                OptionsView(rules: r) { RuleOptions.save($0); onStart($0) }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: cols, spacing: 12) {
                        ForEach(RuleSet.allPresets, id: \.variant) { r in
                            Button { picked = RuleOptions.apply(to: r) } label: { card(r) }
                                .buttonStyle(FlatButtonStyle(fill: Self.color(r.variant), fg: .white, radius: 20))
                                .accessibilityLabel("\(r.name)，\(r.region)，\(r.summary)")
                        }
                    }
                    Text("正在做").font(.system(size: 15, weight: .heavy)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14)
                    LazyVGrid(columns: cols, spacing: 12) {
                        ForEach(upcoming, id: \.self) { n in
                            Text(n).font(.system(size: 14, weight: .semibold)).foregroundStyle(Flat.sub).frame(maxWidth: .infinity, minHeight: 44)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Flat.ink.opacity(0.05)))
                                .accessibilityLabel("\(n)，正在做")
                        }
                    }
                    .padding(.bottom, 22)
                }
                .padding(.horizontal, 22)
            }
        }
        .animation(.easeOut(duration: 0.22), value: picked)
    }

    private func card(_ r: RuleSet) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(r.variant.short).font(.system(size: 23, weight: .black)).lineLimit(1).minimumScaleFactor(0.7)
            Text(r.region).font(.system(size: 13, weight: .semibold)).lineLimit(1).opacity(0.9)
            Spacer(minLength: 8)
            Text(Self.feature(r)).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).opacity(0.9)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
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
    var onStart: (RuleSet) -> Void

    private var horses: Binding<Int> {
        Binding(get: { rules.horseAllHit ? 1 : rules.horseCount }, set: { rules.horseAllHit = $0 == 1; rules.horseCount = $0 })
    }
    private var bases: [Int] { let b = RuleSet.preset(rules.variant).baseScore; return [b, b * 2, b * 5, b * 10] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(rules.region) · \(rules.summary)").font(.system(size: 14, weight: .medium)).foregroundStyle(Flat.sub).lineLimit(2)
            VStack(alignment: .leading, spacing: 14) {
                if rules.supportsHorses {
                    row("抓马", horseHelp) { Choice(options: [(0, "不抓"), (2, "2"), (4, "4"), (6, "6"), (8, "8"), (1, "一码全中")], pick: horses) }
                    Rectangle().fill(Flat.line).frame(height: 1)
                }
                row("底分", "只记胜负，不能充值，也不能兑换。") { Choice(options: bases.map { ($0, "\($0)") }, pick: $rules.baseScore) }
            }
            .padding(18).background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Flat.card))
            Spacer(minLength: 0)
            Button { onStart(rules) } label: {
                Text("开局").font(.system(size: 20, weight: .black)).frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(FlatButtonStyle(fill: PlayPanel.color(rules.variant), fg: .white, radius: 27))
        }
        .padding(.horizontal, 24).padding(.bottom, 18)
    }
    private func row<C: View>(_ t: String, _ sub: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(t).font(.system(size: 17, weight: .heavy))
                Text(sub).font(.system(size: 12)).foregroundStyle(Flat.sub).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            c().fixedSize()
        }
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
        Sheet(title: "好友同桌", onClose: onClose) {
            VStack(spacing: 18) {
                HStack(spacing: 22) {
                    ForEach(0..<4, id: \.self) { i in
                        VStack(spacing: 8) {
                            if i == 0 { Portrait(size: 84) } else {
                                Image(systemName: "plus").font(.system(size: 24, weight: .bold)).foregroundStyle(Flat.ink.opacity(0.35)).frame(width: 84, height: 84)
                                    .background(Circle().strokeBorder(Flat.ink.opacity(0.22), style: StrokeStyle(lineWidth: 2, dash: [6, 6])))
                            }
                            Text(i == 0 ? Pref.nickname : "空位").font(.system(size: 14, weight: .bold)).foregroundStyle(i == 0 ? Flat.ink : Flat.sub)
                        }
                    }
                }
                VStack(spacing: 6) {
                    Text("联机还在做，暂时不能用").font(.system(size: 19, weight: .heavy))
                    Text("做好以后，把这三个位子换成你的朋友，同一张桌子、同一副牌。").font(.system(size: 14)).foregroundStyle(Flat.sub)
                }
                Button(action: onPractice) { Text("先跟王叔他们打一局").font(.system(size: 16, weight: .bold)).padding(.horizontal, 28).frame(height: 48) }
                    .buttonStyle(FlatButtonStyle(fill: Flat.ink, fg: .white, radius: 24))
            }
        }
    }
}

struct RulesPanel: View {
    var onClose: () -> Void
    @State private var pick: VariantID = Pref.lastVariant ?? .sichuanBloodBattle
    var body: some View {
        Sheet(title: "规则", onClose: onClose) {
            HStack(alignment: .top, spacing: 18) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(RuleSet.allPresets, id: \.variant) { r in
                            let on = r.variant == pick
                            Button { pick = r.variant } label: { Text(r.variant.short).font(.system(size: 15, weight: .bold)).frame(width: 128, height: 44) }
                                .buttonStyle(FlatButtonStyle(fill: on ? PlayPanel.color(r.variant) : .clear, fg: on ? .white : Flat.sub))
                                .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.bottom, 14)
                }
                .frame(width: 130)
                ScrollView(.vertical, showsIndicators: false) {
                    let r = RuleSet.preset(pick)
                    VStack(alignment: .leading, spacing: 9) {
                        Text(r.variant.short).font(.system(size: 22, weight: .black))
                        Text("\(r.region) · \(r.summary)").font(.system(size: 13)).foregroundStyle(Flat.sub)
                        ForEach(lines(r), id: \.0) { l in
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Text(l.0).font(.system(size: 14, weight: .heavy)).foregroundStyle(PlayPanel.color(pick)).frame(width: 44, alignment: .leading)
                                Text(l.1).font(.system(size: 14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Flat.card)).padding(.bottom, 18)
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
