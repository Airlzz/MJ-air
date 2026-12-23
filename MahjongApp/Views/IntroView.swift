import SwiftUI

/// 进牌桌的片头：上下黑边，先报玩法，再把三个敌人一个个介绍出来。画面在 Lounge.swift 里演，这里只管字幕。
struct IntroView: View {
    let beat: IntroBeat
    let mode: String
    /// 座位 1…3 的名字和一句话。
    let foes: [Int: (name: String, line: String)]
    @Environment(\.accessibilityReduceMotion) private var still

    /// 谁配哪张牌：李姐做大牌是發，阿强冲得猛是中，王叔装没事是白。
    static let face = [1: 2, 2: 0, 3: 1]
    static let color = [1: Flat.blue, 2: Flat.green, 3: Color(red: 0.86, green: 0.20, blue: 0.13)]

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.62), .black.opacity(0.30), .clear], startPoint: .bottomLeading, endPoint: .init(x: 0.62, y: 0.25))
                .ignoresSafeArea().opacity(beat == .table ? 0 : 1)
            VStack { bar; Spacer(); bar }.ignoresSafeArea()
            FitScale {
                ZStack {
                    switch beat {
                    case .title:
                        VStack(alignment: .leading, spacing: 2) {
                            Text("这一桌").font(.system(size: 20, weight: .bold)).tracking(4).modifier(Slam(delay: 0.25, from: -60))
                            Text(mode).font(.system(size: 78, weight: .black)).modifier(Slam(delay: 0.32, from: -120))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.leading, 26).padding(.bottom, 56)
                        .transition(.opacity)
                    case .foe(let s): card(s).id(s).transition(.identity)
                    case .table: EmptyView()
                    }
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.55), radius: 12, y: 2)
            }
            if case .foe(let s) = beat { Slash(color: Flat.felt).id(s).transition(.identity) }
            if beat == .table { Slash(color: Flat.felt).transition(.identity) }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.2), value: beat)
    }

    private var bar: some View { Color.black.frame(height: 30).padding(.vertical, 0) }

    private func card(_ s: Int) -> some View {
        let f = foes[s] ?? (name: "", line: ""), k = [3: 1, 2: 2, 1: 3][s] ?? 1
        return HStack(alignment: .bottom, spacing: 18) {
            FoeFace(index: Self.face[s] ?? 0).frame(width: 112, height: 150).rotationEffect(.degrees(-7)).modifier(Slam(delay: 0.12, from: -260))
            VStack(alignment: .leading, spacing: 4) {
                Text("敌人 \(["一", "二", "三"][k - 1])").font(.system(size: 17, weight: .heavy)).tracking(3)
                    .padding(.horizontal, 12).frame(height: 30).background(Self.color[s] ?? Flat.felt).modifier(Slam(delay: 0.20, from: -200))
                Text(f.name).font(.system(size: 70, weight: .black)).lineLimit(1).minimumScaleFactor(0.45).modifier(Slam(delay: 0.24, from: -240))
                Text(f.line).font(.system(size: 19, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7).modifier(Slam(delay: 0.34, from: -160))
            }
            .frame(maxWidth: 400, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.leading, 20).padding(.bottom, 50)
        .accessibilityElement(children: .combine)
    }
}

/// 从左边冲进来，刹住。
private struct Slam: ViewModifier {
    var delay: Double
    var from: CGFloat
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.offset(x: on || still ? 0 : from).opacity(on ? 1 : 0)
            .onAppear { withAnimation(.spring(duration: 0.42, bounce: 0.24).delay(delay)) { on = true } }
    }
}

/// 换镜头时斜着扫过去的一道色块，剪辑点藏在它下面。
private struct Slash: View {
    var color: Color
    @State private var t: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, lean = g.size.height * 0.35, band = w * 1.25
            ZStack(alignment: .topLeading) {
                Slant(lean: lean).fill(color).frame(width: band)
                Slant(lean: lean).fill(.white).frame(width: w * 0.05).offset(x: -w * 0.09)
            }
            .offset(x: -w * 0.14 + t * (w * 1.30 + lean))
        }
        .ignoresSafeArea()
        .opacity(still ? Double(1 - t) : 1)
        .allowsHitTesting(false).accessibilityHidden(true)
        .onAppear { withAnimation(.timingCurve(0.45, 0, 0.75, 0.6, duration: 0.36)) { t = 1 } }
    }
}
private struct Slant: Shape {
    var lean: CGFloat
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: .init(x: r.minX, y: r.minY)); p.addLine(to: .init(x: r.maxX, y: r.minY))
            p.addLine(to: .init(x: r.maxX - lean, y: r.maxY)); p.addLine(to: .init(x: r.minX - lean, y: r.maxY)); p.closeSubpath()
        }
    }
}
