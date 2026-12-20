import SwiftUI
import MahjongCore

/// 大厅：选玩法。已经做好的可以直接进；还在路线图上的灰着显示。
struct MenuView: View {
    var onStart: (RuleSet) -> Void
    var onBack: () -> Void = {}

    private let upcoming: [(String, String)] = [
        ("日本立直麻将", "立直 · 宝牌 · 役 · 符"),
        ("上海敲麻", "百搭 · 敲响"),
        ("武汉红中赖子杠", "赖子 · 开口翻"),
        ("长沙麻将", "将牌 258 · 起手胡"),
        ("杭州麻将", "财神 · 爆头"),
        ("东北麻将", "宝牌 · 夹胡"),
        ("福州麻将", "金牌 · 抢金"),
        ("贵阳捉鸡", "冲锋鸡 · 责任鸡"),
    ]

    @State private var picked: RuleSet?

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.06, blue: 0.04), Color(red: 0.03, green: 0.10, blue: 0.08)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("空壳麻将")
                        .font(.system(size: 44, weight: .heavy, design: .serif))
                        .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.85, blue: 0.5), Color(red: 0.85, green: 0.55, blue: 0.2)],
                                                        startPoint: .top, endPoint: .bottom))
                    Text("真实棋牌室 · 地方规则全收录")
                        .font(.system(size: 15, weight: .medium, design: .serif))
                        .foregroundStyle(.white.opacity(0.7))
                    Button(action: onBack) {
                        Label("返回主页", systemImage: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Capsule().fill(.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    Spacer().frame(height: 18)
                    Label("单机：你 + 3 位 AI 牌友", systemImage: "person.3.fill")
                    Label("四人联网：后续版本", systemImage: "network")
                        .opacity(0.5)
                    Spacer()
                    Text("v0.3")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.4))
                }
                .font(.system(size: 14, design: .serif))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 230)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("选择玩法").font(.system(size: 18, weight: .bold, design: .serif)).foregroundStyle(.white)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(RuleSet.allPresets, id: \.variant) { r in
                                Button { picked = RuleOptions.apply(to: r) } label: { card(r.name, r.region, r.summary, enabled: true) }
                                    .buttonStyle(.plain)
                            }
                        }
                        Text("路线图（规则引擎已预留，逐个补全）")
                            .font(.system(size: 14, weight: .semibold, design: .serif))
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.top, 8)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(upcoming, id: \.0) { item in
                                card(item.0, "即将推出", item.1, enabled: false)
                            }
                        }
                    }
                    .padding(.vertical, 20)
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 18)

            if let r = picked {
                Color.black.opacity(0.6).ignoresSafeArea().onTapGesture { picked = nil }
                RuleOptionsView(rules: r, onCancel: { picked = nil }) { final in
                    RuleOptions.save(final)
                    onStart(final)
                }
            }
        }
    }

    func card(_ name: String, _ region: String, _ summary: String, enabled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(name).font(.system(size: 19, weight: .heavy, design: .serif))
                Spacer()
                Text(region).font(.system(size: 11, weight: .medium)).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(.white.opacity(0.12)))
            }
            Text(summary).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(enabled ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.08, green: 0.32, blue: 0.24), Color(red: 0.04, green: 0.18, blue: 0.14)],
                                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                              : AnyShapeStyle(Color.white.opacity(0.05)))
        )
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(enabled ? Color(red: 0.9, green: 0.7, blue: 0.35).opacity(0.6) : .white.opacity(0.08), lineWidth: 1))
        .opacity(enabled ? 1 : 0.55)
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

/// 开桌前的设置：抓马张数、底分。
struct RuleOptionsView: View {
    @State var rules: RuleSet
    var onCancel: () -> Void
    var onStart: (RuleSet) -> Void
    private let gold = Color(red: 0.96, green: 0.78, blue: 0.42)

    private var bases: [Int] {
        let b = RuleSet.preset(rules.variant).baseScore
        return [b, b * 2, b * 5, b * 10]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(rules.name).font(.system(size: 24, weight: .heavy, design: .serif)).foregroundStyle(gold)
            if rules.supportsHorses {
                row("抓马", options: [(0, "不抓"), (2, "2 马"), (4, "4 马"), (6, "6 马"), (8, "8 马"), (1, "一码全中")],
                    selected: rules.horseAllHit ? 1 : rules.horseCount) { n in
                    rules.horseAllHit = n == 1
                    rules.horseCount = n
                }
                Text(horseHelp).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            } else {
                Text("这种玩法没有抓马").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
            }
            row("底分", options: bases.map { ($0, "\($0)") }, selected: rules.baseScore) { rules.baseScore = $0 }
            HStack {
                Spacer()
                Button("返回", action: onCancel).buttonStyle(.bordered).tint(.white)
                Button("开始打牌") { onStart(rules) }.buttonStyle(.borderedProminent).tint(Color(red: 0.75, green: 0.35, blue: 0.1))
            }
            .font(.system(size: 16, weight: .bold, design: .serif))
        }
        .padding(22)
        .frame(width: 600)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(red: 0.07, green: 0.10, blue: 0.09)))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(gold.opacity(0.5), lineWidth: 1))
        .foregroundStyle(.white)
    }

    private var horseHelp: String {
        if rules.horseAllHit { return "胡牌后抓 1 张，几点就算中几马，字牌算 10。得分 ×(1 + 中马数)。" }
        if rules.horseCount == 0 { return "胡牌后直接结算。" }
        return rules.scoring == .hongzhong ? "胡牌后抓 \(rules.horseCount) 张，1、5、9 和红中算中。得分 ×(1 + 中马数)。"
                                           : "胡牌后抓 \(rules.horseCount) 张，从庄家数起数到赢家算中。得分 ×(1 + 中马数)。"
    }

    private func row(_ title: String, options: [(Int, String)], selected: Int, pick: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 16, weight: .bold, design: .serif)).frame(width: 48, alignment: .leading)
            ForEach(options, id: \.0) { o in
                Button { pick(o.0) } label: {
                    Text(o.1).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(selected == o.0 ? gold : .white.opacity(0.1)))
                        .foregroundStyle(selected == o.0 ? .black : .white)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
