import SwiftUI
import MahjongCore

/// 主页：整个画面就是棋牌室，功能直接浮在上面，全都是同一种玻璃，没有底板。
struct HomeOverlay: View {
    let seat: Int
    @Binding var variant: VariantID
    var onTurn: (Int) -> Void
    var onStart: () -> Void
    var onOpen: (Panel) -> Void
    var onTune: () -> Void
    @AppStorage("nickname") private var nickname = "我"
    @State private var on = false
    private let record = PlayerRecord.shared

    var body: some View {
        ZStack {
            HStack(spacing: 10) {
                Button { onOpen(.profile) } label: { me }.buttonStyle(GlassButtonStyle(radius: 29))
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(Pref.nickname)，\(record.title)，打开个人主页").accessibilityAddTraits(.isButton)
                    .modifier(Rise(on: on, order: 0))
                Spacer()
                Button { onOpen(.wardrobe) } label: {
                    HStack(spacing: 7) { Image(systemName: "theatermasks.fill").font(.system(size: 15, weight: .bold)); Text("换人换脸").font(.system(size: 15, weight: .bold)) }.padding(.horizontal, 18).frame(height: 48)
                }
                .buttonStyle(GlassButtonStyle(radius: 24)).modifier(Rise(on: on, order: 0.6))
                icon("book.closed.fill", "规则") { onOpen(.rules) }.modifier(Rise(on: on, order: 1))
                icon("gearshape.fill", "设置") { onOpen(.settings) }.modifier(Rise(on: on, order: 1.6))
            }
            .frame(maxHeight: .infinity, alignment: .top).padding(.top, 16)

            start.frame(width: 268).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.bottom, 40)

            caption.modifier(Rise(on: on, order: 3)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.bottom, 14)
        }
        .foregroundStyle(.white)
        .overlay(alignment: .bottomTrailing) {
            NoGambling(size: 11).shadow(color: .black.opacity(0.6), radius: 3).frame(width: 268).padding(.bottom, 13)
                .modifier(Rise(on: on, order: 7)).allowsHitTesting(false)
        }
        .onAppear { on = true }
    }

    private var me: some View {
        HStack(spacing: 10) {
            Portrait(size: 46)
            VStack(alignment: .leading, spacing: 1) {
                Text(nickname.isEmpty ? "我" : String(nickname.prefix(8))).font(.system(size: 17, weight: .heavy))
                Text(record.hands == 0 ? "新来的" : "\(record.title) · \(record.hands) 局").font(.system(size: 12, weight: .semibold)).opacity(0.9)
            }
        }
        .padding(.leading, 6).padding(.trailing, 20).frame(height: 58)
    }

    private func icon(_ name: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: name).font(.system(size: 17, weight: .bold)).frame(width: 48, height: 48) }
            .buttonStyle(GlassButtonStyle(radius: 24)).accessibilityLabel(label)
    }

    private var start: some View {
        let r = RuleOptions.apply(to: .preset(variant))
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 0) {
                    Text(variant.short).font(.system(size: 38, weight: .black)).lineLimit(1).minimumScaleFactor(0.6)
                        .id(variant).transition(.push(from: .trailing).combined(with: .opacity))
                    Spacer(minLength: 6)
                    arrow("chevron.left", "上一种玩法", -1)
                    arrow("chevron.right", "下一种玩法", 1)
                }
                Text(PlayPanel.feature(r)).font(.system(size: 14, weight: .semibold))
            }
            .shadow(color: .black.opacity(0.55), radius: 8, y: 1)
            .padding(.leading, 6)
            .modifier(Rise(on: on, order: 3))
            Button(action: onStart) {
                HStack {
                    Text("开局").font(.system(size: 26, weight: .black))
                    Spacer()
                    Image(systemName: "arrow.right").font(.system(size: 20, weight: .heavy))
                }
                .padding(.horizontal, 26).frame(height: 62)
            }
            .buttonStyle(GlassButtonStyle(radius: 35))
            .modifier(Rise(on: on, order: 4))
            HStack(spacing: 10) {
                small("牌局参数", "slider.horizontal.3", nil).modifier(Rise(on: on, order: 4.6))
                small("全部玩法", "square.grid.2x2.fill", .play).modifier(Rise(on: on, order: 5))
            }
            Button { onOpen(.online) } label: {
                HStack(spacing: 9) { Image(systemName: "person.2.fill").font(.system(size: 17, weight: .bold)); Text("好友同桌").font(.system(size: 19, weight: .black)); Spacer(); Text("房号联机").font(.system(size: 13, weight: .semibold)).opacity(0.85) }.padding(.horizontal, 24).frame(height: 54)
            }
            .buttonStyle(GlassButtonStyle(radius: 27)).modifier(Rise(on: on, order: 5.8))
        }
    }
    private func arrow(_ i: String, _ label: String, _ d: Int) -> some View {
        Button { withAnimation(.spring(duration: 0.3)) { step(d) }; SoundEngine.shared.play(.clack, volume: 0.4) } label: {
            Image(systemName: i).font(.system(size: 17, weight: .heavy)).frame(width: 44, height: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
    private func step(_ d: Int) {
        let all = RuleSet.allPresets.map(\.variant), i = all.firstIndex(of: variant) ?? 0
        variant = all[(i + d + all.count) % all.count]
    }
    private func small(_ t: String, _ i: String, _ p: Panel?) -> some View {
        Button { if let p { onOpen(p) } else { onTune() } } label: {
            HStack(spacing: 7) { Image(systemName: i).font(.system(size: 14, weight: .bold)); Text(t).font(.system(size: 15, weight: .bold)) }
                .frame(maxWidth: .infinity, minHeight: 46)
        }
        .buttonStyle(GlassButtonStyle(radius: 23))
    }

    /// 封面人物：点开看介绍，左右滑换人。
    private var caption: some View {
        let f = Friend.at(seat)
        return Button { onOpen(.friend) } label: {
            HStack(spacing: 10) {
                FoeFace(index: IntroView.face[seat] ?? 0).frame(width: 33, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(f.name).font(.system(size: 19, weight: .black)).contentTransition(.opacity)
                    HStack(spacing: 5) {
                        ForEach(1..<4, id: \.self) { i in Capsule().fill(.white.opacity(i == seat ? 1 : 0.45)).frame(width: i == seat ? 18 : 6, height: 6) }
                    }
                }
            }
            .padding(.leading, 10).padding(.trailing, 20).frame(height: 58)
        }
        .buttonStyle(GlassButtonStyle(radius: 29))
        .animation(.easeInOut(duration: 0.25), value: seat)
        .accessibilityElement(children: .ignore).accessibilityLabel("牌友\(f.name)，打开介绍").accessibilityAddTraits(.isButton)
        .accessibilityAdjustableAction { onTurn($0 == .increment ? 1 : -1) }
    }
}

/// 右边和上下边缘自然暗下去一点，白字才看得清；没有边界，看不出是一块板。
struct HomeShade: View {
    @State private var on = false
    var body: some View {
        ZStack {
            LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: .black.opacity(0.20), location: 0.66), .init(color: .black.opacity(0.52), location: 1)], startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.clear, .black.opacity(0.28)], startPoint: .init(x: 0.5, y: 0.7), endPoint: .bottom)
        }
        .ignoresSafeArea().opacity(on ? 1 : 0).allowsHitTesting(false).accessibilityHidden(true)
        .onAppear { withAnimation(.easeInOut(duration: 1.1)) { on = true } }
    }
}

/// 坐在那个位置上的牌友：打法、口头禅跟座位走，名字跟人走。
struct Friend {
    var name: String
    let line, style: String
    let traits: [(String, Double)]
    static func at(_ seat: Int) -> Friend { var f = all[seat]!; f.name = Cast.name(seat); return f }
    private static let all: [Int: Friend] = [
        1: Friend(name: "王叔", line: "不急，想好了再打。", style: "稳健型。宁可不胡，也不点炮。", traits: [("进攻", 0.35), ("防守", 0.85), ("做大牌", 0.30), ("手速", 0.30)]),
        2: Friend(name: "李姐", line: "小胡没意思，要胡就胡大的。", style: "大牌型。爱做清一色、对对胡，等得起。", traits: [("进攻", 0.55), ("防守", 0.55), ("做大牌", 0.90), ("手速", 0.60)]),
        3: Friend(name: "阿强", line: "碰！快点快点，到你了。", style: "进攻型。能碰就碰，出牌爱拍桌子。", traits: [("进攻", 0.85), ("防守", 0.35), ("做大牌", 0.45), ("手速", 0.90)]),
    ]
}

/// 牌友介绍：人还在左边看着你，右边一张卡。
struct FriendCard: View {
    let seat: Int
    var onNext: (Int) -> Void
    var onChange: () -> Void
    var onClose: () -> Void
    var body: some View {
        let f = Friend.at(seat)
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
                Button(action: onChange) { Label("换个人坐这儿", systemImage: "theatermasks.fill").font(.system(size: 15, weight: .bold)).frame(maxWidth: .infinity, minHeight: 46) }
                    .buttonStyle(FlatButtonStyle(fill: Flat.ink, fg: .white, radius: 23))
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
