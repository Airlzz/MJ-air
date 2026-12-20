import SwiftUI
import MahjongCore

/// 一局结束的结算面板：谁胡、什么番、每人输赢。
struct SettlementView: View {
    let controller: GameController
    let result: HandResult
    var onExit: () -> Void

    private let gold = Color(red: 0.96, green: 0.78, blue: 0.42)

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 12) {
                Text(result.isExhaustiveDraw ? "流局" : "本局结算")
                    .font(.system(size: 26, weight: .black, design: .serif))
                    .foregroundStyle(gold)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(result.wins) { w in winRow(w) }
                        if !result.notes.isEmpty {
                            Text(result.notes.joined(separator: " · "))
                                .font(.system(size: 13, design: .serif))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
                .frame(maxHeight: 190)
                HStack(spacing: 10) {
                    ForEach(0..<4, id: \.self) { s in
                        VStack(spacing: 3) {
                            Text(controller.names[s]).font(.system(size: 14, weight: .bold, design: .serif))
                            let d = result.deltas[s]
                            Text(d > 0 ? "+\(d)" : "\(d)")
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .foregroundStyle(d > 0 ? gold : d < 0 ? Color(red: 0.55, green: 0.8, blue: 1) : .white.opacity(0.6))
                            Text("共 \(controller.scores[s])").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.06)))
                    }
                }
                HStack(spacing: 14) {
                    Button("返回大厅", action: onExit)
                        .buttonStyle(.bordered)
                        .tint(.white)
                    Button("下一局") { controller.nextHand() }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.75, green: 0.35, blue: 0.1))
                }
                .font(.system(size: 16, weight: .bold, design: .serif))
            }
            .padding(20)
            .frame(width: 640)
            .background(
                RoundedRectangle(cornerRadius: 18)
                    .fill(LinearGradient(colors: [Color(red: 0.12, green: 0.08, blue: 0.05), Color(red: 0.05, green: 0.12, blue: 0.09)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(gold.opacity(0.5), lineWidth: 1))
            )
            .foregroundStyle(.white)
        }
    }

    func winRow(_ w: WinRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(controller.names[w.seat]).font(.system(size: 16, weight: .bold, design: .serif))
                Text(w.isRobKong ? "抢杠胡" : w.isSelfDraw ? "自摸" : "胡 \(controller.names[w.fromSeat ?? 0]) 的牌")
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text("\(w.evaluation.cappedFan) 番").font(.system(size: 15, weight: .heavy, design: .serif)).foregroundStyle(gold)
            }
            HStack(spacing: 1.5) {
                ForEach(w.melds) { m in
                    HStack(spacing: 0) { ForEach(m.tiles) { t in tileImage(t.kind) } }
                        .padding(.trailing, 5)
                }
                ForEach(w.concealed.filter { $0.id != w.tile.id }.sortedForHand(wildcard: controller.game.wildKind)) { t in
                    tileImage(t.kind)
                }
                tileImage(w.tile.kind).padding(.leading, 6)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(gold, lineWidth: 1.5).padding(.leading, 6))
            }
            FlowText(items: w.evaluation.items.map { "\($0.name) \($0.fan)番" }
                     + (w.horses.isEmpty ? [] : [w.horsePoints > 0 ? "中 \(w.horsePoints) 马 ×\(w.horsePoints + 1)" : "没中马"]))
            if !w.horses.isEmpty {
                HStack(spacing: 4) {
                    Text("抓马").font(.system(size: 12, weight: .bold)).foregroundStyle(gold)
                    let hit = Set(w.horseHits.map(\.id))
                    ForEach(w.horses) { t in
                        tileImage(t.kind)
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(gold, lineWidth: hit.contains(t.id) ? 2 : 0))
                            .opacity(hit.contains(t.id) ? 1 : 0.5)
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.06)))
    }

    func tileImage(_ k: TileKind) -> some View {
        Image(uiImage: TileFaceRenderer.uiImage(k)).resizable().frame(width: 24, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

struct FlowText: View {
    let items: [String]
    var body: some View {
        HStack(spacing: 6) {
            ForEach(items, id: \.self) { s in
                Text(s).font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color(red: 0.7, green: 0.25, blue: 0.1).opacity(0.7)))
            }
        }
    }
}
