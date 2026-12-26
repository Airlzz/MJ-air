import SwiftUI
import MahjongCore

/// 大厅：背景是活的棋牌室，四个人在喝茶等你；上面是大块的彩色入口，最大的那个就叫“上桌”。
struct HomeOverlay: View {
    let seat: Int
    @Binding var variant: VariantID
    /// 说话那位的头在屏幕上的位置。
    var headAt: (Int) -> CGPoint?
    var onTurn: (Int) -> Void
    var onStart: () -> Void
    var onOpen: (Panel) -> Void
    var onTune: () -> Void
    @AppStorage("nickname") private var nickname = "我"
    @State private var on = false
    private let record = PlayerRecord.shared

    var body: some View {
        ZStack {
            GoldDust().ignoresSafeArea().opacity(on ? 1 : 0)
            HStack(alignment: .top, spacing: 6) {
                Button { onOpen(.profile) } label: { me }.buttonStyle(PressStyle())
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(Pref.nickname)，\(record.title)，\(record.level) 级，今日目标完成 \(record.today.filter(\.done).count) 个，打开个人主页").accessibilityAddTraits(.isButton)
                    .modifier(Rise(on: on, order: 0))
                Spacer()
                tool("theatermasks.fill", "换装", Color(red: 1, green: 0.55, blue: 0.62)) { onOpen(.wardrobe) }.modifier(Rise(on: on, order: 0.6))
                tool("chart.bar.fill", "战绩", Color(red: 0.55, green: 0.80, blue: 1)) { onOpen(.profile) }.modifier(Rise(on: on, order: 1))
                tool("book.closed.fill", "规则", Color(red: 0.56, green: 0.92, blue: 0.68)) { onOpen(.rules) }.modifier(Rise(on: on, order: 1.4))
                tool("gearshape.fill", "设置", Color(red: 1, green: 0.86, blue: 0.52)) { onOpen(.settings) }.modifier(Rise(on: on, order: 1.8))
            }
            .frame(maxHeight: .infinity, alignment: .top).padding(.top, 14)

            VStack(spacing: 10) {
                table.modifier(Rise(on: on, order: 3))
                HStack(spacing: 10) {
                    door("好友同桌", "开房间，发房号", art: "art_friends", Hue.blue) { onOpen(.online) }.modifier(Rise(on: on, order: 4.2))
                    door("全部玩法", "\(VariantID.allCases.count) 种地方麻将", art: "art_modes", Hue.green) { onOpen(.play) }.modifier(Rise(on: on, order: 5))
                }
            }
            .frame(width: 316).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.bottom, 32)

            chatter.modifier(Rise(on: on, order: 3.6))
        }
        .foregroundStyle(.white)
        .overlay(alignment: .bottomTrailing) {
            NoGambling(size: 11).shadow(color: .black.opacity(0.6), radius: 3).frame(width: 316).padding(.bottom, 10)
                .modifier(Rise(on: on, order: 7)).allowsHitTesting(false)
        }
        .onAppear { on = true }
    }

    // MARK: 左上：我是谁、几级、今天打得怎么样

    private var me: some View {
        HStack(spacing: 10) {
            Portrait(size: 50).overlay(Circle().strokeBorder(LinearGradient(colors: Hue.gold, startPoint: .top, endPoint: .bottom), lineWidth: 2.5))
                .overlay(alignment: .bottom) {
                    Text("\(record.level) 级").font(.system(size: 10, weight: .black)).foregroundStyle(Hue.goldInk).padding(.horizontal, 7).frame(height: 15)
                        .background(Capsule().fill(LinearGradient(colors: Hue.gold, startPoint: .top, endPoint: .bottom))).offset(y: 5)
                }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(nickname.isEmpty ? "我" : String(nickname.prefix(8))).font(.system(size: 17, weight: .heavy)).lineLimit(1)
                    Text(record.hands == 0 ? "新来的" : record.title).font(.system(size: 11, weight: .bold)).opacity(0.8)
                }
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(LinearGradient(colors: Hue.gold, startPoint: .leading, endPoint: .trailing)).frame(width: max(6, 112 * record.levelProgress))
                }
                .frame(width: 112, height: 6)
                let goals = record.today
                HStack(spacing: 4) {
                    Text("今日").font(.system(size: 10, weight: .bold)).opacity(0.75)
                    ForEach(goals) { g in Image(systemName: g.done ? "checkmark.circle.fill" : "circle").font(.system(size: 10, weight: .black)).foregroundStyle(g.done ? Paint.lamp : .white.opacity(0.5)) }
                    if let g = goals.first(where: { !$0.done }) { Text("\(g.name)" + (g.goal > 1 ? " \(g.now)/\(g.goal)" : "")).font(.system(size: 10, weight: .bold)) } else { Text("都完成了").font(.system(size: 10, weight: .bold)).foregroundStyle(Paint.lamp) }
                }
            }
        }
        .padding(.leading, 8).padding(.trailing, 18).frame(height: 68)
        .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(.black.opacity(0.42)))
    }

    private func tool(_ icon: String, _ label: String, _ c: Color, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 20, weight: .bold)).foregroundStyle(LinearGradient(colors: [.white, c], startPoint: .top, endPoint: .bottom)).frame(height: 25)
                Text(label).font(.system(size: 11, weight: .bold))
            }
            .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
            .frame(width: 52, height: 50).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle()).accessibilityLabel(label)
    }

    // MARK: 右边：上桌

    /// 主卡：选玩法、上桌。
    private var table: some View {
        let r = RuleOptions.apply(to: .preset(variant))
        return ZStack(alignment: .topLeading) {
            GameCard(colors: Hue.red, radius: 26)
            Art(name: "art_table").frame(width: 150, height: 135).offset(x: 180, y: -30).allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 2) {
                    arrow("chevron.left", "上一种玩法", -1).padding(.leading, -12)
                    Text(variant.short).font(.system(size: 28, weight: .black)).lineLimit(1).minimumScaleFactor(0.55).frame(maxWidth: 120)
                        .id(variant).transition(.push(from: .trailing).combined(with: .opacity))
                    arrow("chevron.right", "下一种玩法", 1)
                }
                .frame(height: 42)
                Text(PlayPanel.feature(r)).font(.system(size: 12, weight: .semibold)).opacity(0.85).padding(.leading, 6)
            }
            .shadow(color: .black.opacity(0.4), radius: 4, y: 1)
            .padding(.leading, 14).padding(.top, 8)
            HStack(spacing: 10) {
                Button(action: onStart) {
                    HStack(spacing: 8) { Text("上桌").font(.system(size: 28, weight: .black)).tracking(4); Image(systemName: "play.fill").font(.system(size: 17, weight: .black)) }
                        .foregroundStyle(Hue.goldInk).frame(maxWidth: .infinity).frame(height: 58)
                        .background(GameCard(colors: Hue.gold, radius: 29, sweep: true))
                }
                .buttonStyle(PressStyle()).modifier(Breath()).accessibilityLabel("上桌，开一局\(variant.short)")
                Button(action: onTune) {
                    VStack(spacing: 1) { Image(systemName: "slider.horizontal.3").font(.system(size: 18, weight: .bold)); Text("参数").font(.system(size: 10, weight: .bold)) }
                        .frame(width: 58, height: 58).background(Circle().fill(.black.opacity(0.26)))
                }
                .buttonStyle(PressStyle()).accessibilityLabel("牌局参数")
            }
            .padding(.horizontal, 14).padding(.bottom, 14).frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: 146)
    }
    private func arrow(_ i: String, _ label: String, _ d: Int) -> some View {
        Button { withAnimation(.spring(duration: 0.3)) { step(d) }; SoundEngine.shared.play(.clack, volume: 0.4) } label: {
            Image(systemName: i).font(.system(size: 16, weight: .black)).frame(width: 36, height: 42).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
    private func step(_ d: Int) {
        let all = RuleSet.allPresets.map(\.variant), i = all.firstIndex(of: variant) ?? 0
        variant = all[(i + d + all.count) % all.count]
    }
    private func door(_ t: String, _ sub: String, art: String, _ c: [Color], _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            ZStack(alignment: .bottomLeading) {
                GameCard(colors: c, radius: 22)
                Art(name: art).frame(width: 100, height: 75).offset(x: 56, y: -25)
                VStack(alignment: .leading, spacing: 0) {
                    Text(t).font(.system(size: 20, weight: .black))
                    Text(sub).font(.system(size: 11, weight: .semibold)).opacity(0.88)
                }
                .shadow(color: .black.opacity(0.45), radius: 3, y: 1).padding(.leading, 14).padding(.bottom, 10)
            }
            .frame(width: 153, height: 84)
        }
        .buttonStyle(PressStyle()).accessibilityElement(children: .ignore).accessibilityLabel("\(t)，\(sub)").accessibilityAddTraits(.isButton)
    }

    // MARK: 牌友在招呼你

    /// 三位牌友轮流开口，气泡挂在说话那位头顶，跟着人走。点气泡看他的介绍；不用划。
    private var chatter: some View {
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: 1.0 / 20)) { _ in
                let box = g.frame(in: .global), k = max(0.1, box.width / max(1, g.size.width))          // 界面整体缩放过，屏幕坐标要换算回来
                if let h = headAt(seat) {
                    let p = CGPoint(x: (h.x - box.minX) / k, y: (h.y - box.minY) / k)
                    Button { onOpen(.friend) } label: { bubble(tailRight: seat == 2) }.buttonStyle(PressStyle())
                        .fixedSize()          // 对家头顶是招牌，气泡往左让；下家往右让
                        .alignmentGuide(.leading) { d in seat == 3 ? d.width / 2 : seat == 2 ? d.width - 22 : -14 }
                        .frame(width: 0, height: 0, alignment: .init(horizontal: .leading, vertical: .bottom))
                        .position(x: min(max(p.x, seat == 3 ? 92 : 0), g.size.width), y: max(118, p.y - 16))
                        .id(seat).transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(duration: 0.4, bounce: 0.35), value: seat)
        .task {
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(6.5)); if !Task.isCancelled { onTurn(1) } }
        }
    }
    private func bubble(tailRight: Bool) -> some View {
        let f = Friend.at(seat)
        return HStack(spacing: 7) {
            Text(f.name).font(.system(size: 12, weight: .black)).foregroundStyle(Hue.red[0]).lineLimit(1)
            Text(Self.calls[seat] ?? "人齐了，就等你！").font(.system(size: 14, weight: .heavy)).foregroundStyle(Flat.ink).lineLimit(1)
        }
        .padding(.horizontal, 13).frame(height: 34)
        .background(UnevenRoundedRectangle(topLeadingRadius: 17, bottomLeadingRadius: tailRight ? 17 : 5, bottomTrailingRadius: tailRight ? 5 : 17, topTrailingRadius: 17, style: .continuous).fill(.white))
        .shadow(color: .black.opacity(0.35), radius: 6, y: 3).padding(5).contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel("牌友\(f.name)说：\(Self.calls[seat] ?? "")，打开介绍").accessibilityAddTraits(.isButton)
    }
    private static let calls = [1: "来两圈？", 2: "人齐了，就等你上桌！", 3: "快快快，三缺一！"]
}

/// 大厅的颜色：朱红、宝蓝、翠绿三块卡，金色只给最要紧的按钮。
enum Hue {
    static let red = [Color(red: 0.90, green: 0.24, blue: 0.17), Color(red: 0.62, green: 0.05, blue: 0.08)]
    static let blue = [Color(red: 0.24, green: 0.50, blue: 0.98), Color(red: 0.10, green: 0.18, blue: 0.62)]
    static let green = [Color(red: 0.10, green: 0.66, blue: 0.45), Color(red: 0.01, green: 0.34, blue: 0.25)]
    static let gold = [Color(red: 1, green: 0.90, blue: 0.56), Color(red: 0.97, green: 0.66, blue: 0.20)]
    static let goldInk = Color(red: 0.42, green: 0.10, blue: 0.03)
}

/// 游戏卡片：渐变底、上沿一道亮边、下沿一点厚度，隔几秒一道光扫过去。
struct GameCard: View {
    var colors: [Color]
    var radius: CGFloat
    var sweep = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(colors[1]).brightness(-0.12).offset(y: 4)
            shape.fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay { shape.fill(RadialGradient(colors: [.white.opacity(0.28), .clear], center: .init(x: 0.15, y: 0), startRadius: 0, endRadius: 170)) }
                .overlay { if sweep { Shine().clipShape(shape) } }
                .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.65), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2) }
        }
        .compositingGroup().shadow(color: .black.opacity(0.35), radius: 9, y: 6)
    }
}
private struct Shine: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        GeometryReader { g in
            if !still {
                LinearGradient(colors: [.clear, .white.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 46, height: g.size.height * 2).rotationEffect(.degrees(20))
                    .phaseAnimator([false, true]) { v, go in v.offset(x: go ? g.size.width + 60 : -110, y: -g.size.height / 2) } animation: { $0 ? .easeInOut(duration: 1.1).delay(1.9) : .linear(duration: 0.01) }
            }
        }
        .allowsHitTesting(false)
    }
}
/// 主按钮轻轻一呼一吸。
struct Breath: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var on = false
    func body(content: Content) -> some View {
        content.scaleEffect(on ? 1.025 : 1).shadow(color: Paint.lamp.opacity(on ? 0.65 : 0.2), radius: on ? 14 : 6)
            .onAppear { if !still { withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) { on = true } } }
    }
}
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1).brightness(configuration.isPressed ? 0.08 : 0)
            .animation(.spring(duration: 0.22, bounce: 0.4), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, down in if down { SoundEngine.shared.play(.clack, volume: 0.45) } }
    }
}
/// 卡片上的立体插画（Tools/make_brand.py 渲染，透明底）。
struct Art: View {
    var name: String
    private static var cache: [String: UIImage] = [:]
    private var image: UIImage? {
        if let i = Self.cache[name] { return i }
        guard let u = Bundle.main.url(forResource: name, withExtension: "png") ?? Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "UI"), let i = UIImage(contentsOfFile: u.path) else { return nil }
        Self.cache[name] = i
        return i
    }
    var body: some View { if let image { Image(uiImage: image).resizable().scaledToFit().accessibilityHidden(true) } }
}
/// 飘着的金尘。二十来粒，一秒三十帧，几乎不费电。
struct GoldDust: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { t in
            Canvas { c, size in
                let now = t.date.timeIntervalSinceReferenceDate
                for i in 0..<24 {
                    let a = Double((i * 73) % 97) / 97, b = Double((i * 41) % 89) / 89, d = 0.5 + Double((i * 29) % 53) / 53
                    let y = 1.05 - (b + now * 0.018 * d).truncatingRemainder(dividingBy: 1.1), x = a + sin(now * 0.35 * d + Double(i)) * 0.018
                    let r = 1.0 + 1.9 * d, glow = 0.30 + 0.45 * (0.5 + 0.5 * sin(now * 1.6 * d + Double(i) * 2))
                    let box = CGRect(x: x * size.width - r, y: y * size.height - r, width: r * 2, height: r * 2)
                    c.fill(Path(ellipseIn: box.insetBy(dx: -r * 1.6, dy: -r * 1.6)), with: .color(Paint.lamp.opacity(glow * 0.16)))
                    c.fill(Path(ellipseIn: box), with: .color(Color(red: 1, green: 0.88, blue: 0.58).opacity(glow)))
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// 四周压暗、压暖一点，人和卡片才跳得出来。
struct HomeShade: View {
    @State private var on = false
    var body: some View {
        ZStack {
            // 屋里打一盏暖灯，正照着墙上的大字和茶桌
            RadialGradient(colors: [Color(red: 1, green: 0.62, blue: 0.24).opacity(0.34), Color(red: 1, green: 0.45, blue: 0.15).opacity(0.10), .clear], center: .init(x: 0.38, y: 0.24), startRadius: 0, endRadius: 520).blendMode(.plusLighter)
            LinearGradient(stops: [.init(color: .clear, location: 0.40), .init(color: Color(red: 0.10, green: 0.03, blue: 0.02).opacity(0.30), location: 0.66), .init(color: Color(red: 0.10, green: 0.02, blue: 0.02).opacity(0.66), location: 1)], startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.black.opacity(0.42), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.34))
            LinearGradient(colors: [.clear, .black.opacity(0.46)], startPoint: .init(x: 0.5, y: 0.62), endPoint: .bottom)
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
