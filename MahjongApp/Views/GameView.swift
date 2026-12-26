import SwiftUI
import MahjongCore

// MARK: - HUD

struct HUDView: View {
    @Bindable var controller: GameController
    var onExit: () -> Void
    var onSettings: () -> Void
    @AppStorage("showWaits") private var showWaits = true
    @State private var picking = false
    @State private var leaving = false
    @State private var sizing = ProcessInfo.processInfo.environment["MJ_RACK"] != nil
    @AppStorage("tileSize") private var tileSize = 1.5
    @AppStorage("tileSpot") private var tileSpot = 0
    var onAgain: () -> Void = {}

    private let gold = Color(red: 0.96, green: 0.78, blue: 0.42)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                topBar
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 8)

                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: controller.viewing.isFirstPerson)) { _ in        // 镜头在动，名牌一帧不落地跟着；第一人称时名牌不动，停掉省电
                    ZStack {
                        ForEach(0..<4, id: \.self) { s in
                            if !(controller.viewing == .free && s != 0 && controller.scene.badgeAnchor(s, aspect: 2) == nil) { badge(seat: s).position(badgePosition(s, geo.size)) }
                        }
                    }
                }

                ForEach(controller.callouts) { c in
                    Text(c.text)
                        .font(.system(size: c.big ? 54 : 26, weight: .black))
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

                ForEach(controller.bubbles) { b in
                    Text(b.icon).font(.system(size: 46)).shadow(color: .black.opacity(0.5), radius: 5, y: 2)
                        .position(bubblePosition(b.seat, geo.size))
                        .transition(.scale(scale: 0.2, anchor: .bottom).combined(with: .opacity)).allowsHitTesting(false)
                }

                ForEach(Array(controller.speech.keys).sorted(), id: \.self) { s in
                    if let t = controller.speech[s], !controller.chatOpen {
                        Text(t).font(.system(size: 14, weight: .bold)).foregroundStyle(Flat.ink).lineLimit(2).multilineTextAlignment(.center).padding(.horizontal, 12).padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.white)).frame(maxWidth: 190)
                            .position(speechPosition(s, geo.size)).transition(.scale(scale: 0.6).combined(with: .opacity)).allowsHitTesting(false)
                    }
                }

                if sizing { rackPad.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center).offset(y: 14).transition(.scale(scale: 0.92).combined(with: .opacity)) }

                if picking { emotePad.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(.top, 58).padding(.trailing, 18).transition(.scale(scale: 0.9, anchor: .topTrailing).combined(with: .opacity)) }

                if let hint = controller.hint {
                    Text(hint)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Capsule().fill(.black.opacity(0.55)))
                        // 自由视角里名牌会浮在上面，提示放到下边
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: controller.viewing == .free ? .bottom : .top)
                        .padding(controller.viewing == .free ? .bottom : .top, controller.viewing == .free ? 30 : 62)
                }
                if let dice = controller.diceText {
                    Text("骰子 \(dice)")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(gold)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.55)))
                }

                if let until = controller.askUntil {
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        let left = max(0, Int(until.timeIntervalSince(t.date).rounded(.up)))
                        Text("\(left)").font(.system(size: 22, weight: .black)).monospacedDigit()
                            .foregroundStyle(left <= 5 ? Color.white : Paint.ink).frame(width: 46, height: 46)
                            .background(Circle().fill(left <= 5 ? Paint.red : Paint.tile))
                            .accessibilityLabel("还剩 \(left) 秒")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.trailing, 24).padding(.bottom, 112)
                    .allowsHitTesting(false)
                }

                actionArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 24)
                    .padding(.bottom, 18)

                waitsView
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.leading, 76)
                    .padding(.top, geo.size.height * 0.60)      // 自己名牌右边那块空桌面

                if let h = controller.horseShow { horseView(h).transition(.scale.combined(with: .opacity)) }

                if case .handOver(let result) = controller.phase { SettlementView(controller: controller, result: result, onExit: { leaving = true }).transition(.opacity) }
                if case .matchOver(let l, let why) = controller.phase { MatchOverView(controller: controller, log: l, reason: why, onHome: onExit, onAgain: onAgain).transition(.opacity) }

                if controller.chatOpen {
                    ChatPanel(controller: controller).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.top, 60).padding(.leading, 14)      // 靠左：右下角是出牌、胡牌的按钮，不能挡
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                if let b = controller.ballot { BallotView(ballot: b, names: controller.names, onVote: controller.vote).transition(.opacity) }
                if let t = controller.toast {
                    Text(t).font(.system(size: 15, weight: .bold)).foregroundStyle(Flat.ink).padding(.horizontal, 18).frame(height: 40).background(Capsule().fill(Paint.lamp))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 66).transition(.move(edge: .top).combined(with: .opacity)).allowsHitTesting(false)
                }
                if leaving { LeaveConfirm(online: controller.link != nil, onStay: { leaving = false }, onLeave: { leaving = false; onExit() }).transition(.opacity) }

            }
            .animation(.spring(duration: 0.35), value: controller.callouts)
            .animation(.easeOut(duration: 0.5), value: controller.floats)
            .animation(.spring(duration: 0.4, bounce: 0.45), value: controller.bubbles)
            .animation(.spring(duration: 0.25), value: picking)
            .animation(.spring(duration: 0.3), value: sizing)
            .onChange(of: "\(tileSize)\(tileSpot)") { controller.scene.applyRack() }
            .animation(.easeOut(duration: 0.18), value: leaving)
            .animation(.easeOut(duration: 0.22), value: controller.chatOpen)
            .animation(.easeOut(duration: 0.22), value: controller.ballot)
            .animation(.easeOut(duration: 0.22), value: controller.toast)
            .animation(.spring(duration: 0.3), value: controller.speech)
        }
    }

    private func bubblePosition(_ seat: Int, _ size: CGSize) -> CGPoint {
        let p = badgePosition(seat, size)
        return CGPoint(x: p.x + (p.x > size.width * 0.6 ? -58 : 58), y: p.y)
    }
    private func speechPosition(_ seat: Int, _ size: CGSize) -> CGPoint {
        let p = badgePosition(seat, size)
        return CGPoint(x: min(size.width - 100, max(100, p.x)), y: min(size.height - 30, p.y + 46))
    }
    /// 边看着牌边调大小和位置。
    private var rackPad: some View {
        HStack(spacing: 18) {
            SizeSlider(size: $tileSize).frame(width: 180)
            HStack(spacing: 4) {
                ForEach([(-1, "靠左"), (0, "居中"), (1, "靠右")], id: \.0) { v, n in
                    Button { tileSpot = v } label: { Text(n).font(.system(size: 14, weight: .bold)).frame(width: 52, height: 44).background(Capsule().fill(tileSpot == v ? Paint.lamp : .clear)).foregroundStyle(tileSpot == v ? Flat.ink : .white).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityAddTraits(tileSpot == v ? .isSelected : [])
                }
            }
            Button { sizing = false } label: { Text("好了").font(.system(size: 15, weight: .heavy)).foregroundStyle(Flat.ink).frame(width: 64, height: 44).background(Capsule().fill(.white)) }.buttonStyle(.plain)
        }
        .padding(.horizontal, 18).padding(.vertical, 8).foregroundStyle(.white)
        .background(Capsule().fill(.black.opacity(0.66)))
    }
    /// 表情盘：点一个就做。
    private var emotePad: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(52), spacing: 4), count: 6), spacing: 4) {
            ForEach(Emote.all) { e in
                Button { controller.emote(e); picking = false } label: {
                    VStack(spacing: 0) { Text(e.icon).font(.system(size: 27)); Text(e.name).font(.system(size: 11, weight: .bold)) }.frame(width: 52, height: 52).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("表情：\(e.name)")
            }
        }
        .frame(width: 332).padding(8).foregroundStyle(.white)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.black.opacity(0.62)))
    }

    // MARK: 顶栏

    var topBar: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(controller.rules.variant.short).font(.system(size: 16, weight: .black))
                HStack(spacing: 7) {
                    Text(controller.rounds > 0 ? "\(controller.handNumber)/\(controller.rounds) 局" : "第 \(controller.handNumber) 局")
                    if [.cantonese, .riichi].contains(controller.rules.scoring) { Text("\(controller.roundWind.name.prefix(1))风圈") }
                    Text("余 \(max(0, controller.wallRemaining)) 张")
                    if let ms = controller.link?.delay { Text("\(ms) 毫秒").foregroundStyle(ms < 90 ? Color(red: 0.6, green: 0.95, blue: 0.7) : ms < 220 ? Paint.lamp : Color(red: 1, green: 0.6, blue: 0.55)) }
                }
                .font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.86))
            }
            .padding(.horizontal, 14).frame(height: 46).background(chip)
            if let first = controller.keyTiles.first {
                HStack(spacing: 5) {
                    Text(first.label).font(.system(size: 13, weight: .bold))
                    ForEach(controller.keyTiles) { k in Image(uiImage: TileFaceRenderer.uiImage(k.kind)).resizable().frame(width: 25, height: 34).clipShape(RoundedRectangle(cornerRadius: 4)) }
                }
                .padding(.horizontal, 10).frame(height: 46).background(chip)
                .accessibilityElement(children: .ignore).accessibilityLabel(controller.keyTiles.map { "\($0.label)\($0.kind.name)" }.joined(separator: "，"))
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                // 点一下在俯视和座位之间来回切；按住出来全部视角
                Menu {
                    ForEach(CameraMode.menuOrder) { m in Button(m.title) { controller.setCamera(m) } }
                } label: { controller.viewing == .overhead ? tool("回座位", "chair.fill", on: true) : tool("俯视", "arrow.down.to.line") } primaryAction: { controller.flipCamera() }
                Button { controller.setAutoPlay(!controller.autoPlay) } label: { tool(controller.autoPlay ? "托管中" : "托管", controller.autoPlay ? "bolt.fill" : "bolt", on: controller.autoPlay) }
                Button { picking.toggle(); controller.chatOpen = false } label: { tool("表情", "face.smiling.inverse", on: picking) }
                Button { controller.chatOpen.toggle(); picking = false } label: {
                    tool("聊天", "bubble.left.fill", on: controller.chatOpen)
                        .overlay(alignment: .topTrailing) { if controller.unread > 0 { Text("\(min(99, controller.unread))").font(.system(size: 11, weight: .black)).foregroundStyle(.white).padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17).background(Capsule().fill(Flat.red)).offset(x: -2, y: 1) } }
                }
                Button { controller.drink() } label: { tool("喝水", "cup.and.saucer.fill", on: controller.sipping) }.disabled(controller.sipping)
                Menu {
                    Menu("换视角", systemImage: "video") { ForEach(CameraMode.menuOrder) { m in Button(m.title) { controller.setCamera(m) } } }
                    Button("提议重新洗牌", systemImage: "arrow.triangle.2.circlepath") { controller.propose(.redeal) }
                    Button("手牌大小和位置", systemImage: "arrow.left.and.right.square") { sizing = true; picking = false }
                    Button("设置", systemImage: "gearshape") { onSettings() }
                    Button("离桌", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { leaving = true }
                } label: { tool("更多", "ellipsis") }
            }
            .padding(.horizontal, 4).background(chip)
        }
        .padding(.horizontal, 14)
        .foregroundStyle(.white)
    }
    private var chip: some View { RoundedRectangle(cornerRadius: 23, style: .continuous).fill(.black.opacity(0.46)) }

    /// 图标下面带字，一眼知道是什么。
    func tool(_ text: String, _ icon: String, on: Bool = false) -> some View {
        VStack(spacing: 1) {
            Image(systemName: icon).font(.system(size: 16, weight: .bold)).frame(height: 20)
            Text(text).font(.system(size: 10, weight: .bold))
        }
        .foregroundStyle(on ? Paint.lamp : .white).frame(width: 45, height: 46).contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(text).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: 座位信息

    /// 跟着人走的名牌。几个人叠在一条线上时，远的在上，近的往下让，不互相压着。
    func badgePosition(_ seat: Int, _ size: CGSize) -> CGPoint {
        let aspect = Float(size.width / max(1, size.height))
        func raw(_ s: Int) -> CGPoint? {
            guard s != 0, let a = controller.scene.badgeAnchor(s, aspect: aspect) else { return nil }
            return CGPoint(x: min(size.width - 70, max(70, CGFloat(a.x) * size.width)), y: min(size.height - 40, max(80, CGFloat(a.y) * size.height)))
        }
        if seat != 0, controller.viewing != .overhead, raw(seat) != nil {
            var placed: [CGPoint] = controller.viewing == .free ? [CGPoint(x: 36, y: size.height * 0.64)] : []
            let far = (1...3).compactMap { s in controller.scene.badgeAnchor(s, aspect: aspect).map { (s, $0.y) } }.sorted { $0.1 < $1.1 }      // 屏幕上越高的人越远
            for (s, _) in far {
                guard var p = raw(s) else { continue }
                for _ in 0..<3 { for q in placed where abs(q.x - p.x) < 70 && abs(q.y - p.y) < 78 { p.y = q.y + 78 } }
                if s == seat { return p }
                placed.append(p)
            }
        }
        switch seat {
        // 都摆在牌桌外面：左右两家贴着屏幕边，自己在左边那位下面，对家在他左肩旁边（俯视时在桌子左上角外头）
        case 0: return CGPoint(x: 36, y: size.height * 0.64)
        case 1: return CGPoint(x: size.width - 36, y: size.height * 0.445)
        case 2: return controller.viewing == .overhead ? CGPoint(x: size.width * 0.20, y: size.height * 0.27) : CGPoint(x: size.width * (controller.keyTiles.isEmpty ? 0.34 : 0.415), y: 44)
        default: return CGPoint(x: 36, y: size.height * 0.445)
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
        return CGPoint(x: p.x + (p.x > size.width * 0.6 ? -62 : 62), y: p.y)          // 放名牌旁边：名牌上下挨着，放上面会压住别人的
    }

    /// 名牌：窄窄一条竖着放，头像在上，名字和分数在下。横着的太宽，会压到左右两家的牌。
    func badge(seat s: Int) -> some View {
        let wind = ["东", "南", "西", "北"][(s - controller.dealer + 4) % 4], turn = controller.turnSeat == s, n = controller.scores[s]
        return VStack(spacing: -7) {
            PersonaFace(persona: controller.scene.looks[s].persona).scaleEffect(1.45, anchor: .init(x: 0.5, y: 0.30)).frame(width: 42, height: 42).background(Flat.felt).clipShape(Circle())
                .overlay(Circle().strokeBorder(turn ? Paint.lamp : .white.opacity(0.55), lineWidth: turn ? 3 : 1.5))
                .shadow(color: turn ? Paint.lamp.opacity(0.75) : .black.opacity(0.35), radius: turn ? 7 : 3)
                .overlay(alignment: .topLeading) {
                    Text(wind).font(.system(size: 10, weight: .black)).foregroundStyle(.white).frame(width: 17, height: 17).background(Circle().fill(s == controller.dealer ? Flat.red : Color(white: 0.2))).offset(x: -5, y: -2)
                }
                .overlay(alignment: .topTrailing) { marks(s).fixedSize().offset(x: 22, y: -3) }
            VStack(spacing: -1) {
                Text(controller.names[s]).font(.system(size: 11, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white.opacity(0.88))
                Text(signed(n)).font(.system(size: 16, weight: .black)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
                    .foregroundStyle(n > 0 ? Paint.lamp : n < 0 ? Color(red: 0.62, green: 0.83, blue: 1) : .white)
            }
            .padding(.horizontal, 5).frame(width: Self.plate.width, height: 35)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.black.opacity(0.62)))
        }
        .frame(width: Self.plate.width, height: Self.plate.height)
        .overlay { fresh(s) }
        .animation(.easeOut(duration: 0.18), value: controller.latest?.tile.id)
        .animation(.easeOut(duration: 0.3), value: n)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(controller.names[s])，\(wind)家，\(n) 分\(turn ? "，轮到他" : "")")
    }
    static let plate = CGSize(width: 62, height: 70)
    /// 缺哪门、报没报听、胡没胡：小标签挂在头像右上角。
    private func marks(_ s: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if controller.wonSeats.contains(s), controller.rules.bloodBattle { tag("已胡", Color(red: 0.72, green: 0.46, blue: 0.05)) }
            if let m = controller.missingSuits[s] { tag("缺\(m.name)", Flat.red) }
            if controller.readySeats.contains(s) { tag(controller.readyWord, Flat.red) }
        }
    }
    /// 刚打出来的那张放大看。左右两家放头像上面，对家放旁边，都在牌桌外头。
    @ViewBuilder private func fresh(_ s: Int) -> some View {
        if s != 0, let l = controller.latest, l.seat == s, !l.tile.kind.isHidden {
            let at: CGSize = s != 2 ? CGSize(width: 0, height: -64) : CGSize(width: controller.viewing == .overhead ? -56 : 56, height: 0)
            Image(uiImage: TileFaceRenderer.uiImage(l.tile.kind)).resizable().frame(width: 36, height: 49).clipShape(RoundedRectangle(cornerRadius: 6))
                .shadow(color: .black.opacity(0.4), radius: 3, y: 1).offset(at).transition(.scale(scale: 0.5).combined(with: .opacity)).id(l.tile.id)
        }
    }
    private func tag(_ t: String, _ c: Color) -> some View { Text(t).font(.system(size: 9, weight: .black)).foregroundStyle(.white).padding(.horizontal, 4).frame(height: 14).background(Capsule().fill(c)) }

    // MARK: 操作按钮

    @ViewBuilder
    var actionArea: some View {
        switch controller.phase {
        case .turn(let opts):
            HStack(spacing: 12) {
                ForEach(opts.kongKinds, id: \.self) { k in
                    actionButton("杠", sub: k.name, color: Paint.ink) { controller.decide(.kong(k)) }
                }
                if opts.canSelfWin {
                    actionButton(controller.rules.scoring == .cantonese ? "自摸" : "胡", sub: "自摸", color: Paint.red) {
                        controller.decide(.selfWin)
                    }
                }
                if !opts.readyDiscards.isEmpty {
                    actionButton(controller.choosingReady ? "取消" : controller.readyWord, sub: nil, color: controller.choosingReady ? Paint.ink : Paint.red) { controller.toggleReady(opts) }
                }
                if controller.selectedTileID != nil {
                    Text("再点一次打出")
                        .font(.system(size: 13))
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
                    case .win: actionButton("胡", sub: nil, color: Paint.red) { controller.decide(.claim(.win)) }
                    case .kong: actionButton("杠", sub: nil, color: Paint.ink) { controller.decide(.claim(.kong)) }
                    case .pong: actionButton("碰", sub: nil, color: Paint.green) { controller.decide(.claim(.pong)) }
                    case .chi(let start):
                        actionButton("吃", sub: "\(start.rank)\(start.rank + 1)\(start.rank + 2)", color: Paint.green) {
                            controller.decide(.claim(opt))
                        }
                    }
                }
                actionButton("过", sub: nil, color: Paint.ink.opacity(0.55)) { controller.decide(.pass) }
            }
        case .exchange:
            HStack(spacing: 12) {
                Text("已选 \(controller.exchangeSelection.count)/3")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                actionButton("换", sub: "确认", color: Paint.red) { controller.confirmExchange() }
                    .opacity(controller.exchangeSelection.count == 3 ? 1 : 0.5)
            }
        case .missingSuit(let suggested):
            HStack(spacing: 12) {
                Text("定缺").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                ForEach(controller.rules.tileSet.suitsPresent, id: \.self) { s in
                    actionButton(s.name, sub: s == suggested ? "推荐" : nil,
                                 color: s == suggested ? Paint.red : Paint.ink) {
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
                Text(title).font(.system(size: title.count > 1 ? 22 : 30, weight: .black))
                if let sub { Text(sub).font(.system(size: 11, weight: .bold)).opacity(0.8) }
            }
            .foregroundStyle(color)
            .frame(width: 58, height: 72)
        }
        .buttonStyle(TileButtonStyle(depth: 8, radius: 11))
    }

    func horseView(_ h: HorseShow) -> some View {
        VStack(spacing: 10) {
            Text("\(controller.names[h.seat]) \(controller.rules.scoring == .changsha ? "扎鸟" : "抓马")").font(.system(size: 18, weight: .heavy)).foregroundStyle(gold)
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
            Text(h.summary ?? " ").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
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
            let waits = showWaits ? controller.humanWaits : []
            if !waits.isEmpty {
                HStack(spacing: 4) {
                    Text("听").font(.system(size: 13, weight: .bold)).foregroundStyle(gold)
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
