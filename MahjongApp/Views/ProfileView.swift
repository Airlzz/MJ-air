import SwiftUI
import MahjongCore

/// 个人主页：左边是你自己坐在桌前，昵称做成墙上的大字；右边是战绩。
struct ProfileView: View {
    var onName: (String) -> Void
    var onDress: () -> Void
    var onClose: () -> Void
    @AppStorage("nickname") private var nickname = "我"
    @State private var draft = ""
    @State private var editing = false
    @State private var asking = false
    private let r = PlayerRecord.shared

    var body: some View {
        ZStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    summary
                    if r.recent.isEmpty { empty } else { trend; favourite; history }
                }
                .padding(.vertical, 16)
            }
            .frame(width: 400).frame(maxWidth: .infinity, alignment: .trailing)
            .ignoresSafeArea(edges: .vertical)

            Button(action: onClose) { Image(systemName: "chevron.left").font(.system(size: 17, weight: .heavy)).frame(width: 46, height: 46) }
                .buttonStyle(FlatButtonStyle(fill: Flat.ink, fg: .white, radius: 23)).accessibilityLabel("返回主页")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.top, 16)

            HStack(spacing: 10) {
                name
                Button(action: onDress) { Label("换形象", systemImage: "theatermasks.fill").font(.system(size: 15, weight: .heavy)).padding(.horizontal, 18).frame(height: 58) }
                    .buttonStyle(FlatButtonStyle(fill: Flat.ink.opacity(0.82), fg: .white, radius: 20))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.bottom, 8)
        }
        .alert("改昵称", isPresented: $editing) {
            TextField("最多 8 个字", text: $draft)
            Button("保存") {
                nickname = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8))
                onName(Pref.nickname)
            }
            Button("取消", role: .cancel) {}
        } message: { Text("会显示在牌桌上和身后的墙上，最多 8 个字。") }
        .alert("清空战绩？", isPresented: $asking) {
            Button("清空", role: .destructive) { r.clear() }
            Button("取消", role: .cancel) {}
        } message: { Text("局数、胡牌率和最近记录都会删掉，找不回来。") }
    }

    private var name: some View {
        Button { draft = nickname == "我" ? "" : nickname; editing = true } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(nickname.isEmpty ? "我" : nickname).font(.system(size: 20, weight: .black))
                    Text(r.title).font(.system(size: 13, weight: .semibold)).opacity(0.85)
                }
                Image(systemName: "pencil").font(.system(size: 16, weight: .heavy))
            }
            .padding(.horizontal, 18).frame(height: 58)
        }
        .buttonStyle(FlatButtonStyle(fill: Flat.ink.opacity(0.82), fg: .white, radius: 20))
        .accessibilityElement(children: .ignore).accessibilityLabel("昵称\(Pref.nickname)，点一下修改").accessibilityAddTraits(.isButton)
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12, content: c)
            .foregroundStyle(Flat.ink)
            .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Flat.card))
    }
    private func head(_ t: String) -> some View { Text(t).font(.system(size: 16, weight: .heavy)) }

    private var summary: some View {
        card {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("胡牌率").font(.system(size: 14, weight: .semibold)).foregroundStyle(Flat.sub)
                    Text(r.winRate).font(.system(size: 60, weight: .black)).monospacedDigit().foregroundStyle(Flat.blue).padding(.vertical, -6)
                }
                Spacer()
                Text("\(r.hands) 局，胡了 \(r.wins) 局").font(.system(size: 14, weight: .semibold)).foregroundStyle(Flat.sub).padding(.bottom, 8)
            }
            HStack(spacing: 0) {
                stat("自摸", "\(r.selfDraws)")
                stat("最大番", "\(r.bestFan)")
                stat("单局最高", r.best > 0 ? "+\(r.best)" : "0")
            }
            if let n = r.next {
                VStack(alignment: .leading, spacing: 7) {
                    GeometryReader { g in
                        Capsule().fill(Flat.ink.opacity(0.08))
                        Capsule().fill(Flat.blue).frame(width: max(8, g.size.width * n.progress))
                    }
                    .frame(height: 8)
                    Text("再打 \(n.left) 局，称号升到“\(n.title)”").font(.system(size: 13, weight: .medium)).foregroundStyle(Flat.sub)
                }
            }
        }
    }
    private func stat(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(v).font(.system(size: 24, weight: .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(t).font(.system(size: 13, weight: .medium)).foregroundStyle(Flat.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var empty: some View {
        card {
            head("还没有战绩")
            Text("自己动手打完一局就会记在这里，托管的不算。").font(.system(size: 14)).foregroundStyle(Flat.sub)
        }
    }

    /// 最近 20 局输赢：往上赢，往下输。
    private var trend: some View {
        let logs = Array(r.recent.prefix(20).reversed()), top = Double(logs.map { abs($0.delta) }.max() ?? 1)
        let sum = logs.map(\.delta).reduce(0, +)
        return card {
            HStack {
                head("最近 \(logs.count) 局")
                Spacer()
                Text(sum > 0 ? "+\(sum)" : "\(sum)").font(.system(size: 18, weight: .heavy)).monospacedDigit().foregroundStyle(sum > 0 ? Flat.red : Flat.ink)
            }
            HStack(spacing: 4) {
                ForEach(logs) { h in
                    let k = sqrt(Double(abs(h.delta)) / max(1, top)) * 32          // 开方：小输小赢也看得见
                    VStack(spacing: 2) {
                        Capsule().fill(Flat.red).frame(height: h.delta > 0 ? max(5, k) : 0).frame(height: 32, alignment: .bottom)
                        Capsule().fill(h.delta == 0 ? Flat.ink.opacity(0.15) : Flat.ink.opacity(0.75)).frame(height: h.delta < 0 ? max(5, k) : h.delta == 0 ? 3 : 0).frame(height: 32, alignment: .top)
                    }
                    .frame(maxWidth: 14)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("最近 \(logs.count) 局合计 \(sum) 分")
            HStack(spacing: 14) { key(Flat.red, "赢"); key(Flat.ink.opacity(0.75), "输") }
        }
    }
    private func key(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) { Circle().fill(c).frame(width: 8, height: 8); Text(t).font(.system(size: 12, weight: .medium)).foregroundStyle(Flat.sub) }
    }

    private var favourite: some View {
        let g = Dictionary(grouping: r.recent, by: \.variant).sorted { ($0.value.count, $0.key.rawValue) > ($1.value.count, $1.key.rawValue) }.prefix(3)
        return card {
            head("常打的玩法")
            ForEach(Array(g), id: \.key) { e in
                HStack {
                    Circle().fill(PlayPanel.color(e.key)).frame(width: 10, height: 10)
                    Text(e.key.short).font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text("\(e.value.count) 局，胡 \(e.value.filter(\.won).count) 局").font(.system(size: 14)).foregroundStyle(Flat.sub)
                }
            }
        }
    }

    private var history: some View {
        card {
            head("对局记录")
            ForEach(r.recent) { h in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(h.variant.short).font(.system(size: 15, weight: .bold))
                        Text(h.date, format: .dateTime.month().day().hour().minute()).font(.system(size: 12)).foregroundStyle(Flat.sub)
                    }
                    Spacer()
                    Text(h.draw ? "流局" : h.won ? (h.selfDraw ? "自摸" : "胡牌") + (h.fan > 0 ? " \(h.fan) 番" : "") : "没胡").font(.system(size: 13, weight: .semibold)).foregroundStyle(Flat.sub)
                    Text(h.delta > 0 ? "+\(h.delta)" : "\(h.delta)").font(.system(size: 18, weight: .heavy)).monospacedDigit().foregroundStyle(h.delta > 0 ? Flat.red : Flat.ink).frame(width: 74, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
            Button { asking = true } label: { Text("清空战绩").font(.system(size: 14, weight: .bold)).frame(maxWidth: .infinity, minHeight: 44) }
                .buttonStyle(FlatButtonStyle(fill: Flat.ink.opacity(0.06), radius: 22))
        }
    }
}
