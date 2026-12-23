import SwiftUI
import MahjongCore

/// 主页：左边是棋牌室里喝茶的四个人（3D，见 Scene/Lounge.swift），右边一整块色板，只有一件事——开局。
struct HomeOverlay: View {
    let seat: Int
    @Binding var variant: VariantID
    var onTurn: (Int) -> Void
    var onStart: () -> Void
    var onOpen: (Panel) -> Void
    @AppStorage("nickname") private var nickname = "我"
    private let record = PlayerRecord.shared

    private var cover: Cover { Cover.all[seat] }
    private var fg: Color { cover.light ? Flat.ink : .white }

    var body: some View {
        ZStack {
            // 顶栏
            HStack(spacing: 10) {
                Button { onOpen(.profile) } label: { me }.buttonStyle(.plain)
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(Pref.nickname)，\(record.title)，打开个人主页").accessibilityAddTraits(.isButton)
                Spacer()
                icon("book.closed.fill", "规则") { onOpen(.rules) }
                icon("gearshape.fill", "设置") { onOpen(.settings) }
            }
            .frame(maxHeight: .infinity, alignment: .top).padding(.top, 16)

            start.frame(width: 286).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).padding(.top, 34)

            caption.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.bottom, 8)
        }
        .foregroundStyle(fg)
        .animation(.easeInOut(duration: 0.5), value: seat)
        .overlay(alignment: .bottomTrailing) {
            NoGambling(size: 11)
                .padding(.horizontal, 12).frame(height: 24).background(Capsule().fill(Flat.ink.opacity(0.82)))
                .frame(width: 286).allowsHitTesting(false)
        }
    }

    private var me: some View {
        HStack(spacing: 10) {
            Portrait(size: 46)
            VStack(alignment: .leading, spacing: 1) {
                Text(nickname.isEmpty ? "我" : String(nickname.prefix(8))).font(.system(size: 17, weight: .heavy))
                Text(record.hands == 0 ? "新来的" : "\(record.title) · \(record.hands) 局").font(.system(size: 12, weight: .semibold)).opacity(0.9)
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 6).padding(.trailing, 20).frame(height: 58)
        .background(Capsule().fill(Flat.ink.opacity(0.82))).contentShape(Capsule())
    }

    private func icon(_ name: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: name).font(.system(size: 17, weight: .bold)).frame(width: 46, height: 46) }
            .buttonStyle(FlatButtonStyle(fill: fg.opacity(0.14), fg: fg, radius: 23)).accessibilityLabel(label)
    }

    private var start: some View {
        let r = RuleOptions.apply(to: .preset(variant))
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 0) {
                    Text(variant.short).font(.system(size: 40, weight: .black)).lineLimit(1).minimumScaleFactor(0.6)
                        .id(variant).transition(.push(from: .trailing).combined(with: .opacity))
                    Spacer(minLength: 6)
                    arrow("chevron.left", "上一种玩法", -1)
                    arrow("chevron.right", "下一种玩法", 1)
                }
                Text(PlayPanel.feature(r) + (r.scoring == .riichi ? "" : " · 底分 \(r.baseScore)")).font(.system(size: 14, weight: .semibold)).opacity(0.92)
            }
            Button(action: onStart) {
                HStack {
                    Text("开局").font(.system(size: 26, weight: .black))
                    Spacer()
                    Image(systemName: "arrow.right").font(.system(size: 22, weight: .heavy))
                }
                .padding(.horizontal, 26).frame(height: 68)
            }
            .buttonStyle(FlatButtonStyle(fill: cover.light ? Flat.red : .white, fg: cover.light ? .white : Flat.ink, radius: 34))
            HStack(spacing: 10) {
                small("全部玩法", "square.grid.2x2.fill", .play)
                small("好友同桌", "person.2.fill", .online)
            }
        }
    }
    private func arrow(_ i: String, _ label: String, _ d: Int) -> some View {
        Button { withAnimation(.spring(duration: 0.3)) { step(d) }; SoundEngine.shared.play(.clack, volume: 0.4) } label: {
            Image(systemName: i).font(.system(size: 17, weight: .heavy)).frame(width: 40, height: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
    private func step(_ d: Int) {
        let all = RuleSet.allPresets.map(\.variant), i = all.firstIndex(of: variant) ?? 0
        variant = all[(i + d + all.count) % all.count]
    }
    private func small(_ t: String, _ i: String, _ p: Panel) -> some View {
        Button { onOpen(p) } label: {
            HStack(spacing: 7) { Image(systemName: i).font(.system(size: 14, weight: .bold)); Text(t).font(.system(size: 15, weight: .bold)) }
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(FlatButtonStyle(fill: Flat.ink.opacity(0.82), fg: .white, radius: 24))
    }

    /// 封面人物：点开看介绍，左右滑换人。
    private var caption: some View {
        let f = Friend.all[seat]!
        return Button { onOpen(.friend) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.name).font(.system(size: 20, weight: .black))
                    HStack(spacing: 5) {
                        ForEach(1..<4, id: \.self) { i in Capsule().fill(.white.opacity(i == seat ? 1 : 0.4)).frame(width: i == seat ? 18 : 6, height: 6) }
                    }
                }
                Image(systemName: "chevron.up").font(.system(size: 13, weight: .heavy))
            }
            .padding(.horizontal, 18).frame(height: 58)
        }
        .buttonStyle(FlatButtonStyle(fill: Flat.ink.opacity(0.82), fg: .white, radius: 20))
        .accessibilityElement(children: .ignore).accessibilityLabel("牌友\(f.name)，打开介绍").accessibilityAddTraits(.isButton)
        .accessibilityAdjustableAction { onTurn($0 == .increment ? 1 : -1) }
    }
}

/// 主页右边的整块色板，铺满到屏幕边。
struct HomeSlab: View {
    let color: Color
    var body: some View {
        GeometryReader { g in
            let k = FitScale<EmptyView>.factor(g.size), right = max(g.safeAreaInsets.trailing, 22 * k)
            UnevenRoundedRectangle(topLeadingRadius: 34 * k, bottomLeadingRadius: 34 * k, style: .continuous).fill(color)
                .frame(width: (286 + 26) * k + right, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
                .frame(width: g.size.width + g.safeAreaInsets.trailing, alignment: .trailing)
                .offset(y: -g.safeAreaInsets.top)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct Friend {
    let name, line, style: String
    let traits: [(String, Double)]
    static let all: [Int: Friend] = [
        1: Friend(name: "王叔", line: "不急，想好了再打。", style: "稳健型。宁可不胡，也不点炮。", traits: [("进攻", 0.35), ("防守", 0.85), ("做大牌", 0.30), ("手速", 0.30)]),
        2: Friend(name: "李姐", line: "小胡没意思，要胡就胡大的。", style: "大牌型。爱做清一色、对对胡，等得起。", traits: [("进攻", 0.55), ("防守", 0.55), ("做大牌", 0.90), ("手速", 0.60)]),
        3: Friend(name: "阿强", line: "碰！快点快点，到你了。", style: "进攻型。能碰就碰，出牌爱拍桌子。", traits: [("进攻", 0.85), ("防守", 0.35), ("做大牌", 0.45), ("手速", 0.90)]),
    ]
}

/// 牌友介绍：人还在左边看着你，右边一张卡。
struct FriendCard: View {
    let seat: Int
    var onNext: (Int) -> Void
    var onClose: () -> Void
    var body: some View {
        let f = Friend.all[seat]!
        Sheet(title: f.name, onClose: onClose) {
            VStack(alignment: .leading, spacing: 12) {
                Text("“\(f.line)”").font(.system(size: 17, weight: .bold))
                Text(f.style).font(.system(size: 14)).foregroundStyle(Flat.sub).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 12) {
                    ForEach(f.traits, id: \.0) { t in
                        HStack(spacing: 12) {
                            Text(t.0).font(.system(size: 14, weight: .semibold)).frame(width: 48, alignment: .leading)
                            GeometryReader { g in
                                Capsule().fill(Flat.ink.opacity(0.08))
                                Capsule().fill(seat == 1 ? Flat.green : Flat.red).frame(width: g.size.width * t.1)
                            }
                            .frame(height: 8)
                        }
                        .accessibilityElement(children: .ignore).accessibilityLabel("\(t.0) \(Int(t.1 * 100))")
                    }
                }
                .padding(.top, 4)
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    step("chevron.left", "上一位", -1)
                    step("chevron.right", "下一位", 1)
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 18)
            .id(seat).transition(.opacity)
        }
        .frame(width: 330)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.vertical, 14)
        .animation(.easeInOut(duration: 0.3), value: seat)
    }
    private func step(_ i: String, _ t: String, _ d: Int) -> some View {
        Button { onNext(d) } label: {
            HStack(spacing: 6) {
                if d < 0 { Image(systemName: i) }
                Text(t)
                if d > 0 { Image(systemName: i) }
            }
            .font(.system(size: 15, weight: .bold)).frame(maxWidth: .infinity, minHeight: 46)
        }
        .buttonStyle(FlatButtonStyle(fill: Flat.card, radius: 23))
    }
}
