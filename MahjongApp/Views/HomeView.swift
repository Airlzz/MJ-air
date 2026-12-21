import SwiftUI
import MahjongCore

/// 主页上面那层薄薄的信息。真正的菜单是桌上的牌（见 Scene/Lobby.swift）。
struct HomeOverlay: View {
    var onProfile: () -> Void
    @AppStorage("nickname") private var nickname = "我"
    private let record = PlayerRecord.shared

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [.black.opacity(0.42), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.3)).ignoresSafeArea().allowsHitTesting(false)
                HStack(alignment: .top) {
                    Button(action: onProfile) { plate }.buttonStyle(.plain).accessibilityLabel("\(Pref.nickname)，\(record.title)，打开设置")
                    Spacer()
                    HStack(spacing: 7) {
                        Circle().fill(Paint.lamp).frame(width: 8, height: 8)
                        Text(Pref.lastVariant.map { "三缺一，入座接着打\(RuleSet.preset($0).name)" } ?? "三缺一，就等你").font(.system(size: 14, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13).padding(.vertical, 8)
                    .background(Capsule().fill(.black.opacity(0.42)))
                }
                .padding(.top, 14)
                .frame(maxHeight: .infinity, alignment: .top)

                NoGambling()
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(Capsule().fill(.black.opacity(0.5)))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .offset(y: geo.safeAreaInsets.bottom - 5)
                    .allowsHitTesting(false)
            }
        }
    }

    private var plate: some View {
        HStack(spacing: 10) {
            Text(String(Pref.nickname.prefix(1))).font(.system(size: 22, weight: .black)).foregroundStyle(Paint.red)
                .frame(width: 36, height: 42).modifier(TileShape(depth: 4, radius: 7))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(nickname.isEmpty ? "我" : String(nickname.prefix(8))).font(.system(size: 16, weight: .heavy))
                    Text(record.title).font(.system(size: 11, weight: .bold)).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Paint.green))
                }
                Text(record.hands == 0 ? "还没开过张" : "\(record.hands) 局 · 胡牌率 \(record.winRate)").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.85))
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 8).padding(.trailing, 16).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.black.opacity(0.42)))
    }
}

/// 认识牌友：镜头凑到本人面前，旁边一张介绍。
struct FriendCard: View {
    let seat: Int
    var onNext: (Int) -> Void
    var onClose: () -> Void
    private struct Info { let name, line, style: String; let traits: [(String, Double)] }
    private static let all: [Int: Info] = [
        1: Info(name: "王叔", line: "不急，想好了再打。", style: "稳健型。宁可不胡，也不点炮。", traits: [("进攻", 0.35), ("防守", 0.85), ("做大牌", 0.30), ("手速", 0.30)]),
        2: Info(name: "李姐", line: "小胡没意思，要胡就胡大的。", style: "大牌型。爱做清一色、对对胡，等得起。", traits: [("进攻", 0.55), ("防守", 0.55), ("做大牌", 0.90), ("手速", 0.60)]),
        3: Info(name: "阿强", line: "碰！快点快点，到你了。", style: "进攻型。能碰就碰，出牌爱拍桌子。", traits: [("进攻", 0.85), ("防守", 0.35), ("做大牌", 0.45), ("手速", 0.90)]),
    ]
    var body: some View {
        let f = Self.all[seat]!
        HStack {
            Spacer()
            TablePanel(title: "friends", titleText: "牌友", onClose: onClose) {
                VStack(alignment: .leading, spacing: 11) {
                    Text(f.name).font(.system(size: 30, weight: .black))
                    Text("“\(f.line)”").font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                    Text(f.style).font(.system(size: 13)).foregroundStyle(.white.opacity(0.78)).fixedSize(horizontal: false, vertical: true)
                    ForEach(f.traits, id: \.0) { t in
                        HStack(spacing: 10) {
                            Text(t.0).font(.system(size: 13, weight: .semibold)).frame(width: 46, alignment: .leading)
                            GeometryReader { g in
                                Capsule().fill(.black.opacity(0.3))
                                Capsule().fill(Paint.tile).frame(width: g.size.width * t.1)
                            }
                            .frame(height: 7)
                        }
                        .accessibilityElement(children: .ignore).accessibilityLabel("\(t.0) \(Int(t.1 * 100))")
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        Button { onNext(-1) } label: { Label("上一位", systemImage: "chevron.left").font(.system(size: 14, weight: .bold)).foregroundStyle(Paint.ink).frame(maxWidth: .infinity, minHeight: 38) }.buttonStyle(.tile)
                        Button { onNext(1) } label: { Label("下一位", systemImage: "chevron.right").labelStyle(.titleAndIcon).font(.system(size: 14, weight: .bold)).foregroundStyle(Paint.ink).frame(maxWidth: .infinity, minHeight: 38) }.buttonStyle(.tile)
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 12)
                .id(seat).transition(.opacity)
            }
            .frame(width: 330)
        }
        .padding(.vertical, 12).padding(.trailing, 6)
    }
}
