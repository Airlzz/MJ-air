import SwiftUI
import MahjongCore

/// 一局结束的结算面板：谁胡、什么番、每人输赢。
struct SettlementView: View {
    let controller: GameController
    let result: HandResult
    var onExit: () -> Void

    private let gold = Paint.lamp

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).padding(-400).ignoresSafeArea()
            VStack(spacing: 12) {
                Word(name: result.isExhaustiveDraw ? "draw" : "settle", height: 36).accessibilityHidden(false).accessibilityLabel(result.isExhaustiveDraw ? "流局" : "本局结算")
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(result.wins) { w in winRow(w) }
                        if !result.notes.isEmpty {
                            Text(result.notes.joined(separator: " · "))
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
                .frame(maxHeight: 190)
                HStack(spacing: 10) {
                    ForEach(0..<4, id: \.self) { s in
                        VStack(spacing: 3) {
                            Text(controller.names[s]).font(.system(size: 14, weight: .bold))
                            let d = result.deltas[s]
                            Text(d > 0 ? "+\(d)" : "\(d)")
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .foregroundStyle(d > 0 ? gold : d < 0 ? Color(red: 0.55, green: 0.8, blue: 1) : .white.opacity(0.6))
                            Text("共 \(controller.scores[s])").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.22)))
                    }
                }
                HStack(spacing: 14) {
                    Button(action: onExit) { Text("返回大厅").font(.system(size: 16, weight: .bold)).foregroundStyle(Paint.ink).frame(width: 130, height: 42) }.buttonStyle(.tile)
                    Button { controller.nextHand() } label: { Text("下一局").font(.system(size: 18, weight: .black)).foregroundStyle(.white).frame(width: 150, height: 42) }.buttonStyle(.redTile)
                }
                .font(.system(size: 16, weight: .bold))
            }
            .padding(20)
            .frame(width: 640)
            .background(Felt())
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 27, style: .continuous).fill(LinearGradient(colors: [Color(red: 0.90, green: 0.87, blue: 0.83), Paint.rim, Color(red: 0.60, green: 0.56, blue: 0.51)], startPoint: .top, endPoint: .bottom)))
            .foregroundStyle(.white)
        }
    }

    private var bird: Bool { controller.rules.scoring == .changsha }
    /// 各地叫法：番、台、分、份。
    private var unit: String {
        switch controller.rules.scoring {
        case .taiwan: return "台"
        case .fuzhou, .guiyang: return "分"
        case .changsha: return "份"
        default: return "番"
        }
    }
    private func total(_ w: WinRecord) -> String {
        let e = w.evaluation
        switch controller.rules.scoring {
        case .riichi: return [Riichi.limitName(fan: e.totalFan, fu: e.fu), "\(e.totalFan) 番 \(e.fu) 符"].compactMap { $0 }.joined(separator: " · ")
        case .shanghai, .fuzhou, .guiyang: return "\(e.pointsPerPayer) 分"
        default: return "\(e.cappedFan) \(unit)"
        }
    }

    func winRow(_ w: WinRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(controller.names[w.seat]).font(.system(size: 16, weight: .bold))
                Text(w.isRobKong ? "抢杠胡" : w.isSelfDraw ? "自摸" : "胡 \(controller.names[w.fromSeat ?? 0]) 的牌")
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text(total(w)).font(.system(size: 15, weight: .heavy)).foregroundStyle(gold)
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
            FlowText(items: w.evaluation.items.map { $0.fan > 0 ? "\($0.name) \($0.fan)\(unit)" : $0.name }
                     + (w.horses.isEmpty ? [] : [bird ? (w.horsePoints > 0 ? "中 \(w.horsePoints) 鸟" : "没中鸟") : w.horsePoints > 0 ? "中 \(w.horsePoints) 马 ×\(w.horsePoints + 1)" : "没中马"]))
            if !w.horses.isEmpty {
                HStack(spacing: 4) {
                    Text(bird ? "扎鸟" : "抓马").font(.system(size: 12, weight: .bold)).foregroundStyle(gold)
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
        .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.22)))
    }

    func tileImage(_ k: TileKind) -> some View {
        Image(uiImage: TileFaceRenderer.uiImage(k)).resizable().frame(width: 24, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

struct FlowText: View {
    let items: [String]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84, maximum: 170), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 5) {
            ForEach(items, id: \.self) { s in
                Text(s).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color(red: 0.7, green: 0.25, blue: 0.1).opacity(0.7)))
            }
        }
    }
}
