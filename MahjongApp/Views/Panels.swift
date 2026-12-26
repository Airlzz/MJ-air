import SwiftUI
import MahjongCore

/// 玩法大厅：每种玩法一张牌；没做好的扣着。
struct PlayPanel: View {
    var start: VariantID?
    var onStart: (RuleSet) -> Void
    var onClose: () -> Void
    @State private var picked: RuleSet?
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    static func color(_ v: VariantID) -> Color {
        switch v {
        case .sichuanBloodBattle, .hongzhong112, .guobiao, .wuhan, .changsha, .dongbei: return Flat.red
        case .guangdongTuidao136, .guangdong100, .cantoneseJiPing, .hangzhou, .guiyang, .fuzhou, .wuxi: return Flat.green
        default: return Flat.blue
        }
    }
    static func feature(_ r: RuleSet) -> String {
        let special: [VariantID: String] = [.riichi: "立直宝牌", .shanghai: "敲牌算花", .wuhan: "红中赖子杠", .changsha: "起手胡扎鸟", .hangzhou: "白板财神", .dongbei: "报听摸宝", .fuzhou: "开金", .guiyang: "捉鸡", .wuxi: "数花起胡"]
        let k = special[r.variant] ?? (r.bloodBattle ? "血战到底" : r.wildcard != .none ? "红中癞子" : r.minFan > 0 ? "\(r.minFan) 番起胡" : r.allowChi ? "可吃碰杠" : "不能吃")
        return "\(r.tileSet.tileCount) 张 · \(k)"
    }

    var body: some View {
        Sheet(title: picked?.variant.short ?? "全部玩法", back: picked != nil && start == nil, onClose: { if picked == nil || start != nil { onClose() } else { picked = nil } }) {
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
                    Color.clear.frame(height: 22)
                }
                .padding(.horizontal, 22)
            }
        }
        .onAppear { if let v = start { picked = RuleOptions.apply(to: .preset(v)) } }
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
        let d = UserDefaults.standard, k = "rules.\(base.variant.rawValue)"
        if let x = d.data(forKey: k), let r = try? JSONDecoder().decode(RuleSet.self, from: x), r.variant == base.variant { return .sanitized(r) }
        var r = base
        r.rounds = 8
        return r
    }
    static func save(_ r: RuleSet) { UserDefaults.standard.set(try? JSONEncoder().encode(RuleSet.sanitized(r)), forKey: "rules.\(r.variant.rawValue)") }
}

/// 牌局参数。能调的都摆出来，不适用这种玩法的不显示。
struct OptionsView: View {
    @State var rules: RuleSet
    var online = false
    var action = "开局"
    @AppStorage("handWash") private var handWash = false
    var onStart: (RuleSet) -> Void

    private var horses: Binding<Int> { Binding(get: { rules.horseAllHit ? 1 : rules.horseCount }, set: { rules.horseAllHit = $0 == 1; rules.horseCount = $0 }) }
    private var rounds: Binding<Int> { Binding(get: { rules.totalRounds }, set: { rules.rounds = $0 }) }
    private var seconds: Binding<Int> { Binding(get: { rules.turnTime }, set: { rules.turnSeconds = $0 }) }
    private var streak: Binding<Int> { Binding(get: { rules.streakMode }, set: { rules.streakBonus = $0 }) }
    private var hasScoring: Bool { rules.supportsHorses || rules.canCapFan || rules.canSetMinFan }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    group("场次") {
                        row("局数", "打满以后看总账，快结束时可以商量加局") { Choice(options: RuleSet.roundChoices.map { ($0, $0 == 0 ? "不限" : "\($0)") }, pick: rounds) }
                        if online { row("出牌限时", "超时由电脑代打，连着两次就托管") { Choice(options: RuleSet.timeChoices.map { ($0, "\($0) 秒") }, pick: seconds) } }
                        row("洗牌", handWash ? "木桌，四个人一起搓牌，骰子用手抛" : "自动麻将机洗好升上来") { Choice(options: [(false, "自动"), (true, "手搓")], pick: $handWash) }
                    }
                    if hasScoring { group("算分") {
                        if rules.supportsHorses { row(rules.scoring == .changsha ? "扎鸟" : "抓马", horseHelp) { Choice(options: horseOptions, pick: horses) } }
                        if rules.canBonusStreak { row("连庄加码", streakHelp) { Choice(options: rules.horseAllHit || rules.horseCount == 0 ? [(0, "不加"), (1, "加分")] : [(0, "不加"), (1, "加分"), (2, "加马")], pick: streak) } }
                        if rules.canCapFan { row("封顶", "番数再多也只算到这里") { Choice(options: rules.capChoices.map { ($0, "\($0) 番") }, pick: $rules.fanCap) } }
                        if rules.canSetMinFan { row("起胡", "不够番数不能胡") { Choice(options: rules.minFanChoices.map { ($0, $0 == 0 ? "不限" : "\($0) 番") }, pick: $rules.minFan) } }
                    } }
                    if rules.canToggleDiscardWin || rules.canToggleMultiple || rules.canToggleSevenPairs || rules.canToggleRobKong || rules.canToggleExchange {
                        group("胡牌") {
                            if rules.canToggleDiscardWin { row("点炮胡", rules.allowDiscardWin ? "别人打的牌也能胡" : "只能自摸") { flip($rules.allowDiscardWin, "点炮胡") } }
                            if rules.canToggleMultiple, rules.allowDiscardWin { row("一炮多响", rules.multipleWinners ? "几家同时能胡就一起胡" : "只有离得最近的那家能胡") { flip($rules.multipleWinners, "一炮多响") } }
                            if rules.canToggleRobKong { row("抢杠胡", "别人补杠的那张牌可以胡") { flip($rules.allowRobKong, "抢杠胡") } }
                            if rules.canToggleSevenPairs { row("七对", "七个对子算胡") { flip($rules.sevenPairs, "七对") } }
                            if rules.canToggleExchange { row("换三张", "开局每人换出去三张同花色的牌") { flip($rules.exchangeThree, "换三张") } }
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Button { var r = RuleSet.preset(rules.variant); r.rounds = 8; withAnimation { rules = r } } label: { Text("恢复默认").font(.system(size: 15, weight: .bold)).padding(.horizontal, 20).frame(minHeight: 52) }.buttonStyle(FlatButtonStyle(fill: Flat.card, radius: 26))
                Button { onStart(.sanitized(rules)) } label: { Text(action).font(.system(size: 20, weight: .black)).frame(maxWidth: .infinity, minHeight: 52) }.buttonStyle(FlatButtonStyle(fill: Flat.green, fg: .white, radius: 26))
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 16)
    }
    private func group<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.system(size: 14, weight: .heavy)).foregroundStyle(Flat.sub).padding(.leading, 4)
            VStack(alignment: .leading, spacing: 13, content: c).padding(16).background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Flat.card))
        }
    }
    private func flip(_ on: Binding<Bool>, _ name: String) -> some View { Toggle(name, isOn: on).labelsHidden().tint(Flat.green) }
    private func row<C: View>(_ t: String, _ sub: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.system(size: 16, weight: .heavy))
                Text(sub).font(.system(size: 12)).foregroundStyle(Flat.sub).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            c().fixedSize()
        }
    }
    private var horseOptions: [(Int, String)] {
        let n = rules.horseChoices.map { v in (v, v == 0 ? (rules.scoring == .changsha ? "不扎" : "不抓") : rules.scoring == .hongzhong ? "\(v)-\(v + 2)" : "\(v)") }
        return rules.scoring == .changsha ? n : n + [(1, "爆炸马")]
    }
    private var streakHelp: String {
        switch rules.streakMode {
        case 1: return "每连一庄，和庄家的输赢多 1 分，跟着马一起翻"
        case 2: return "庄家每连一庄，胡了多抓 2 张马"
        default: return "庄家连着坐庄，不另外加"
        }
    }
    private var horseHelp: String {
        if rules.horseAllHit { return "只翻 1 张，数字几就中几马，红中和字牌算 10。得分 = 底 1 + 中马数" }
        if rules.horseCount == 0 { return "胡牌后直接结算" }
        if rules.scoring == .changsha { return "翻 \(rules.horseCount) 张，落在谁头上谁那份翻倍" }
        return (rules.scoring == .hongzhong ? "有红中抓 \(rules.horseCount) 张，没红中抓 \(rules.horseCount + 2) 张；1、5、9 和红中算中" : "抓 \(rules.horseCount) 张，从庄家数到赢家算中") + "。得分 = 底 1 + 中马数"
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
    /// 新玩法各自的特别规矩；各地本来就有不同打法，这里写的是本游戏用的那一套。
    private static let local: [VariantID: [(String, String)]] = [
        .riichi: [("立直", "门清听牌时押 1000 点立直，之后不能换牌。第一巡内胡算一发，胡了再翻里宝牌。"), ("振听", "自己打过听的牌，或者放过了能胡的牌，就只能自摸。"), ("宝牌", "翻开的指示牌的下一张是宝牌，每张加一番；开杠再翻一张。宝牌不算役，没有役不能胡。"), ("流局", "听牌的人向没听的人收听牌料，一共 3000。庄家胡或听牌就连庄，每本场加 300。"), ("本版", "没有赤宝牌，不设中途流局，允许食断。")],
        .shanghai: [("敲牌", "听牌以后要先按“敲”，敲过才能胡，之后不能再换牌。"), ("花", "中发白和八张花都算花，摸到就补。风刻加 1 花，杠也加花。"), ("算分", "（1 + 花数）× 2 的番数次方，20 分封顶，叫一个勒子。"), ("番", "清一色 2 番；混一色、碰碰胡、门前清、大吊车、杠开、抢杠、海底各 1 番；字一色、清碰直接勒子。不带七对。")],
        .wuhan: [("赖子", "翻开一张，它的下一张是赖子，能当任何牌。"), ("红中杠", "红中不能用来组牌，摸到就单张开杠；赖子也可以这样杠掉。手里有红中不能胡。"), ("开口", "必须吃、碰或明杠过才能胡。"), ("屁胡", "将要二、五、八，手里最多一张赖子当别的用。"), ("大胡", "清一色、将一色、碰碰胡、全求人、杠上开花、抢杠、海底，各 3 番，不限将。"), ("算分", "番数翻倍计，6 番封顶。红中杠、明杠 1 番，赖子杠、暗杠 2 番，没用赖子叫硬胡加 1 番。放炮的多付一倍。")],
        .changsha: [("起手胡", "发完牌就有四张一样（四喜）、没有二五八（板板胡）、缺一门（缺一色）、两副暗刻（六六顺），当场向三家收分。"), ("小胡", "将要二、五、八，点炮 1 份，自摸 2 份。"), ("大胡", "碰碰胡、清一色、七小对、将将胡、全求人、杠上开花、杠上炮、抢杠、海底，每样 6 份，不限将，可以叠加。"), ("扎鸟", "胡牌后翻牌，从庄家数起落在谁头上，谁那份翻倍。"), ("庄家", "输赢都多一份底。")],
        .hangzhou: [("财神", "白板是财神，能当任何牌；打出来别人不能吃碰。"), ("胡牌", "只能自摸，可以抢杠。"), ("爆头", "财神做将、别的都成牌了，摸什么都胡，翻一倍。"), ("财飘", "已经爆头还打出一张财神，再摸牌胡，每飘一次再翻一倍。"), ("庄家", "和庄家之间的输赢乘 2，连庄再翻，最多乘 8。")],
        .dongbei: [("条件", "万条筒三门都要有，要有幺九或字牌，要有刻子（中发白做将也行），还要开过门。凑七对不受这些限制。"), ("报听", "听牌后先按“听”，报了听才能胡，之后不能换牌。"), ("摸宝", "第一家报听时定一张宝牌，只有报听的人能看。摸到宝直接胡；正好听的就是宝，叫对宝。"), ("算分", "夹胡、自摸、杠开、庄家各 1 番，飘胡、七对、摸宝 2 番，豪华七对、对宝 3 番。没开门的、放炮的多付一番。没报听就点炮，一个人包三家。")],
        .fuzhou: [("花", "东南西北中发白和八张花都算花，摸到就补。"), ("开金", "补完花翻一张，剩下三张同样的牌是金，能当任何牌。"), ("三金倒", "三张金都在手里，不管牌型直接胡。"), ("金雀 金龙", "两张金做将是金雀，三张金做一副是金龙。"), ("算分", "（5 + 花 + 金 + 杠 + 连庄）× 2，再加特殊胡：金龙 120、金雀 60、三金倒 40、天胡和无花无杠 30、一张花 15。自摸三家都付。"), ("本版", "没有抢金。")],
        .guiyang: [("缺一门", "胡牌时只能有两门花色。"), ("通行证", "平胡想胡别人打的牌，自己要先有杠；自摸不用。"), ("鸡", "幺鸡每张 1 分。胡牌后翻一张，它的下一张也是鸡；翻到九条，幺鸡变金鸡，翻倍。"), ("冲锋鸡", "全场第一张打出去的幺鸡多算一份；被人碰走就成了责任鸡，打的人多赔一份。"), ("豆", "明杠点杠的人付 3 分，补杠和暗杠三家各付 3 分。没听牌的人，鸡和豆都不算。"), ("查叫", "流局时没听牌的赔给听牌的。")],
        .wuxi: [("花", "花牌每张 1 花。东南西北中发白：碰 1 花，手里自己凑成三张 2 花，明杠 3 花，暗杠 4 花。万条筒：明杠 1 花，暗杠 2 花。"), ("起胡", "自摸至少 2 花，胡别人打的牌至少 3 花。"), ("算分", "花数 × 2 的番数次方，30 封顶，叫满贯。点炮的一个人付，自摸三家都付。"), ("番", "自摸、混一色、碰碰胡、大吊车、杠开各 1 番。"), ("满贯", "清一色、七对、混一色碰碰胡直接满贯；字一色、清一色碰碰胡、清一色七对算两个满贯。这些不用数花。"), ("坐庄", "谁胡谁坐庄，流局不换；一炮多响由庄家的下家坐。"), ("本版", "无锡各处打法不一，这里取常见的一套，没有流局双算和包三摊。")],
    ]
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
        o += Self.local[r.variant] ?? []
        if r.scoring != .changsha, r.supportsHorses { o.append(("抓马", (r.scoring == .hongzhong ? "胡了以后抓牌，1、5、9 和红中算中马。分 4-6、6-8、8-10 三档：胡的牌里有红中抓少的，没红中抓多的。" : "胡了以后抓牌，从庄家数起数到赢家算中马。") + "得分 = 底 1 + 中马数。爆炸马只翻一张，数字几就中几马。"))
        if r.canBonusStreak { o.append(("连庄", "可以选加码：加分是每连一庄，和庄家的输赢多 1 分；加马是庄家每连一庄多抓 2 张马。")) }
        if [.hongzhong, .guangdongTuidao, .cantonese].contains(r.scoring) { o.append(("亮牌", "一局打完，四家一起倒牌。")) }
        if r.quietWins { o.append(("亮牌", "胡了只亮胡的那一张，手牌扣到局末。暗杠翻开一张，让大家知道杠的是什么。")) }
        o.append(("记分", "从 0 记起，赢了是正，输了是负。")) }
        return o
    }
}
