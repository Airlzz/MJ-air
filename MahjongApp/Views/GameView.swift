import SwiftUI
import RealityKit
import MahjongCore

struct GameView: View {
    let rules: RuleSet
    var onExit: () -> Void

    @State private var scene = TableScene()
    @State private var controller: GameController?
    @State private var lastDrag: CGSize = .zero
    @State private var lastMagnify: CGFloat = 1

    var body: some View {
        ZStack {
            RealityView { content in
                scene.setup(content: &content)
            }
            .ignoresSafeArea()
            .gesture(
                SpatialTapGesture().targetedToAnyEntity().onEnded { value in
                    if let id = scene.tileID(from: value.entity) { controller?.tapTile(id) }
                }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { v in
                        let dx = Float(v.translation.width - lastDrag.width)
                        let dy = Float(v.translation.height - lastDrag.height)
                        lastDrag = v.translation
                        scene.orbit(dx: dx, dy: dy)
                    }
                    .onEnded { _ in lastDrag = .zero }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { v in
                        scene.zoom(Float(v.magnification / lastMagnify))
                        lastMagnify = v.magnification
                    }
                    .onEnded { _ in lastMagnify = 1 }
            )

            if let c = controller {
                HUDView(controller: c, onExit: {
                    c.stop()
                    onExit()
                })
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }   // 打牌时不自动锁屏
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .background(Color.black)
        .onAppear {
            if controller == nil {
                let c = GameController(rules: rules, scene: scene)
                controller = c
                c.start()
            }
        }
        .onDisappear { controller?.stop() }
    }
}

// MARK: - HUD

struct HUDView: View {
    @Bindable var controller: GameController
    var onExit: () -> Void
    @State private var showCameraMenu = false

    private let gold = Color(red: 0.96, green: 0.78, blue: 0.42)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                topBar
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 8)

                TimelineView(.periodic(from: .now, by: 1.0 / 15)) { _ in        // 镜头、人物在动，名牌跟着走
                    ZStack {
                        ForEach(0..<4, id: \.self) { s in
                            badge(seat: s)
                                .position(badgePosition(s, geo.size))
                        }
                    }
                }

                ForEach(controller.callouts) { c in
                    Text(c.text)
                        .font(.system(size: c.big ? 54 : 26, weight: .black, design: .serif))
                        .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.92, blue: 0.6), Color(red: 1, green: 0.55, blue: 0.15)],
                                                        startPoint: .top, endPoint: .bottom))
                        .shadow(color: .black.opacity(0.8), radius: 6, y: 3)
                        .position(calloutPosition(c.seat, geo.size))
                        .transition(.scale(scale: 1.8).combined(with: .opacity))
                }

                ForEach(controller.floats) { f in
                    Text(f.delta > 0 ? "+\(f.delta)" : "\(f.delta)")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundStyle(f.delta > 0 ? Color(red: 1, green: 0.82, blue: 0.3) : Color(red: 0.6, green: 0.85, blue: 1))
                        .shadow(color: .black, radius: 3)
                        .position(floatPosition(f.seat, geo.size))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if let hint = controller.hint {
                    Text(hint)
                        .font(.system(size: 15, weight: .semibold, design: .serif))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Capsule().fill(.black.opacity(0.55)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding(.top, 84)
                }
                if let dice = controller.diceText {
                    Text("骰子 \(dice)")
                        .font(.system(size: 20, weight: .bold, design: .serif))
                        .foregroundStyle(gold)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.55)))
                }

                actionArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 24)
                    .padding(.bottom, 18)

                waitsView
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.leading, 36)
                    .padding(.top, 262)      // 自己名牌下方、手牌上方，不挡牌友

                if let h = controller.horseShow { horseView(h).transition(.scale.combined(with: .opacity)) }

                if case .handOver(let result) = controller.phase {
                    SettlementView(controller: controller, result: result, onExit: onExit)
                        .transition(.opacity)
                }

                if controller.loading {
                    ZStack {
                        Color.black.opacity(0.85).ignoresSafeArea()
                        VStack(spacing: 14) {
                            ProgressView().tint(gold)
                            Text("正在布置棋牌室、刻牌面…")
                                .font(.system(size: 16, design: .serif))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                    }
                }
            }
            .animation(.spring(duration: 0.35), value: controller.callouts)
            .animation(.easeOut(duration: 0.5), value: controller.floats)
        }
    }

    // MARK: 顶栏

    var topBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(controller.rules.name).font(.system(size: 15, weight: .bold, design: .serif))
                HStack(spacing: 8) {
                    Text("第 \(controller.handNumber) 局")
                    if controller.rules.scoring == .cantonese {
                        Text("\(controller.roundWind.name.prefix(1))风圈")
                    }
                    Text("余 \(max(0, controller.wallRemaining)) 张")
                }
                .font(.system(size: 12, design: .serif))
                .foregroundStyle(.white.opacity(0.75))
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.45)))
            Spacer()
            Menu {
                ForEach(CameraMode.menuOrder) { m in
                    Button(m.title + (m == .free ? "（拖动旋转、双指缩放）" : "")) { controller.setCamera(m) }
                }
            } label: {
                pill("视角", systemImage: "video.fill")
            }
            Button { controller.setAutoPlay(!controller.autoPlay) } label: {
                pill(controller.autoPlay ? "托管中" : "托管", systemImage: controller.autoPlay ? "bolt.fill" : "bolt", active: controller.autoPlay)
            }
            Button(action: onExit) { pill("离桌", systemImage: "rectangle.portrait.and.arrow.right") }
        }
        .padding(.horizontal, 18)
        .foregroundStyle(.white)
    }

    func pill(_ text: String, systemImage: String, active: Bool = false) -> some View {
        Label(text, systemImage: systemImage)
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(active ? gold.opacity(0.85) : Color.black.opacity(0.45)))
            .foregroundStyle(active ? .black : .white)
    }

    // MARK: 座位信息

    func badgePosition(_ seat: Int, _ size: CGSize) -> CGPoint {
        if let a = controller.scene.badgeAnchor(seat, aspect: Float(size.width / max(1, size.height))) {
            return CGPoint(x: min(size.width - 70, max(70, CGFloat(a.x) * size.width)), y: min(size.height - 40, max(80, CGFloat(a.y) * size.height)))
        }
        switch seat {
        case 0: return CGPoint(x: 86, y: size.height * 0.60)
        case 1: return CGPoint(x: size.width - 86, y: size.height * 0.36)
        case 2: return CGPoint(x: size.width * (controller.scene.cameraMode == .lookUp ? 0.375 : 0.5), y: 34)
        default: return CGPoint(x: 86, y: size.height * 0.36)
        }
    }

    func calloutPosition(_ seat: Int, _ size: CGSize) -> CGPoint {
        if controller.scene.badgeAnchor(seat, aspect: 2) != nil { let p = badgePosition(seat, size); return CGPoint(x: p.x, y: max(60, p.y - 60)) }
        switch seat {
        case 0: return CGPoint(x: size.width * 0.5, y: size.height * 0.62)
        case 1: return CGPoint(x: size.width * 0.76, y: size.height * 0.40)
        case 2: return CGPoint(x: size.width * 0.5, y: size.height * 0.24)
        default: return CGPoint(x: size.width * 0.24, y: size.height * 0.40)
        }
    }

    func floatPosition(_ seat: Int, _ size: CGSize) -> CGPoint {
        let p = badgePosition(seat, size)
        return CGPoint(x: p.x, y: p.y - 46)
    }

    func badge(seat s: Int) -> some View {
        let windNames = ["东", "南", "西", "北"]
        let wind = windNames[(s - controller.dealer + 4) % 4]
        let isTurn = controller.turnSeat == s
        return VStack(spacing: 3) {
            HStack(spacing: 5) {
                Text(wind)
                    .font(.system(size: 12, weight: .black, design: .serif))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(s == controller.dealer ? Color(red: 0.8, green: 0.15, blue: 0.1) : Color.white.opacity(0.18)))
                Text(controller.names[s]).font(.system(size: 14, weight: .bold, design: .serif))
                if s == controller.dealer {
                    Text("庄").font(.system(size: 11, weight: .black)).foregroundStyle(.black)
                        .padding(.horizontal, 4).background(RoundedRectangle(cornerRadius: 3).fill(gold))
                }
            }
            HStack(spacing: 6) {
                Text("\(controller.scores[s])")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(gold)
                if let m = controller.missingSuits[s] {
                    Text("缺\(m.name)").font(.system(size: 11, weight: .bold)).padding(.horizontal, 5)
                        .background(Capsule().fill(Color(red: 0.6, green: 0.1, blue: 0.1)))
                }
                if controller.wonSeats.contains(s) && controller.rules.bloodBattle {
                    Text("已胡").font(.system(size: 11, weight: .bold)).padding(.horizontal, 5)
                        .background(Capsule().fill(Color(red: 0.75, green: 0.5, blue: 0.1)))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.black.opacity(0.5))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isTurn ? gold : .clear, lineWidth: 2))
                .shadow(color: isTurn ? gold.opacity(0.6) : .clear, radius: 8)
        )
    }

    // MARK: 操作按钮

    @ViewBuilder
    var actionArea: some View {
        switch controller.phase {
        case .turn(let opts):
            HStack(spacing: 12) {
                ForEach(opts.kongKinds, id: \.self) { k in
                    actionButton("杠", sub: k.name, color: Color(red: 0.2, green: 0.45, blue: 0.85)) { controller.decide(.kong(k)) }
                }
                if opts.canSelfWin {
                    actionButton(controller.rules.scoring == .cantonese ? "自摸" : "胡", sub: "自摸", color: Color(red: 0.85, green: 0.2, blue: 0.12)) {
                        controller.decide(.selfWin)
                    }
                }
                if controller.selectedTileID != nil {
                    Text("再点一次打出")
                        .font(.system(size: 13, design: .serif))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(8)
                        .background(Capsule().fill(.black.opacity(0.4)))
                }
            }
        case .claim(let tile, let options):
            HStack(spacing: 12) {
                VStack(spacing: 2) {
                    Image(uiImage: TileFaceRenderer.uiImage(tile.kind)).resizable().frame(width: 30, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    Text(tile.kind.name).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                }
                ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                    switch opt {
                    case .win: actionButton("胡", sub: nil, color: Color(red: 0.85, green: 0.2, blue: 0.12)) { controller.decide(.claim(.win)) }
                    case .kong: actionButton("杠", sub: nil, color: Color(red: 0.2, green: 0.45, blue: 0.85)) { controller.decide(.claim(.kong)) }
                    case .pong: actionButton("碰", sub: nil, color: Color(red: 0.15, green: 0.55, blue: 0.3)) { controller.decide(.claim(.pong)) }
                    case .chi(let start):
                        actionButton("吃", sub: "\(start.rank)\(start.rank + 1)\(start.rank + 2)", color: Color(red: 0.55, green: 0.35, blue: 0.15)) {
                            controller.decide(.claim(opt))
                        }
                    }
                }
                actionButton("过", sub: nil, color: Color(white: 0.35)) { controller.decide(.pass) }
            }
        case .exchange:
            HStack(spacing: 12) {
                Text("已选 \(controller.exchangeSelection.count)/3")
                    .font(.system(size: 14, weight: .semibold, design: .serif)).foregroundStyle(.white)
                actionButton("换", sub: "确认", color: Color(red: 0.75, green: 0.5, blue: 0.1)) { controller.confirmExchange() }
                    .opacity(controller.exchangeSelection.count == 3 ? 1 : 0.5)
            }
        case .missingSuit(let suggested):
            HStack(spacing: 12) {
                Text("定缺").font(.system(size: 16, weight: .bold, design: .serif)).foregroundStyle(.white)
                ForEach(controller.rules.tileSet.suitsPresent, id: \.self) { s in
                    actionButton(s.name, sub: s == suggested ? "推荐" : nil,
                                 color: s == suggested ? Color(red: 0.8, green: 0.3, blue: 0.1) : Color(white: 0.3)) {
                        controller.decide(.missingSuit(s))
                    }
                }
            }
        default:
            EmptyView()
        }
    }

    func actionButton(_ title: String, sub: String?, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(title).font(.system(size: 26, weight: .black, design: .serif))
                if let sub { Text(sub).font(.system(size: 10, weight: .semibold)).opacity(0.85) }
            }
            .foregroundStyle(.white)
            .frame(width: 64, height: 64)
            .background(
                Circle().fill(RadialGradient(colors: [color.opacity(1), color.opacity(0.65)], center: .topLeading, startRadius: 2, endRadius: 70))
                    .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1.5))
                    .shadow(color: color.opacity(0.7), radius: 8, y: 3)
            )
        }
        .buttonStyle(.plain)
    }

    func horseView(_ h: HorseShow) -> some View {
        VStack(spacing: 10) {
            Text("\(controller.names[h.seat]) 抓马").font(.system(size: 18, weight: .heavy, design: .serif)).foregroundStyle(gold)
            HStack(spacing: 8) {
                ForEach(0..<h.total, id: \.self) { i in
                    if i < h.tiles.count {
                        let hit = h.hits.contains(h.tiles[i].id)
                        Image(uiImage: TileFaceRenderer.uiImage(h.tiles[i].kind)).resizable().frame(width: 42, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(gold, lineWidth: hit ? 3 : 0))
                            .opacity(hit ? 1 : 0.55)
                            .offset(y: hit ? -6 : 0)
                    } else {
                        RoundedRectangle(cornerRadius: 5).fill(Color(white: 0.9)).frame(width: 42, height: 56)
                    }
                }
            }
            Text(h.summary ?? " ").font(.system(size: 15, weight: .bold, design: .serif)).foregroundStyle(.white)
        }
        .padding(.horizontal, 22).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 16).fill(.black.opacity(0.72)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(gold.opacity(0.5), lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.2), value: h.tiles.count)
    }

    @ViewBuilder
    var waitsView: some View {
        if case .turn = controller.phase {
            EmptyView()
        } else {
            let waits = controller.humanWaits
            if !waits.isEmpty {
                HStack(spacing: 4) {
                    Text("听").font(.system(size: 13, weight: .bold, design: .serif)).foregroundStyle(gold)
                    ForEach(waits, id: \.self) { k in
                        Image(uiImage: TileFaceRenderer.uiImage(k)).resizable().frame(width: 21, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.5)))
            }
        }
    }
}
