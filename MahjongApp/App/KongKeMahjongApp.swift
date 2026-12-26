import SwiftUI
import RealityKit
import MahjongCore

@main
struct KongKeMahjongApp: App {
    init() { Pref.register() }
    var body: some SwiftUI.Scene {
        WindowGroup {
            RootView()
                .statusBarHidden()
                .preferredColorScheme(.dark)
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
    }
}

enum Panel: Equatable { case play, online, friend, profile, rules, settings, wardrobe }

/// 全程只有一间棋牌室：主页、牌局都在同一个 3D 场景里，换的只是镜头和上面那层界面。
struct RootView: View {
    @State private var scene = TableScene()
    @State private var controller: GameController?
    @State private var link = RoomLink()
    @State private var panel: Panel?
    @State private var shown: Panel?
    @State private var ready = false
    @State private var splash = true
    @State private var curtain: Color?          // 离桌、跳过时的幕布
    @State private var walking = false          // 四个人正从茶几走去牌桌
    @State private var beat: IntroBeat?         // 片头演到哪了
    @State private var gate = true              // 还没点“开始”：画面上只有房间和人
    @State private var tuning: VariantID?       // 从主页直接进某种玩法的参数页
    @State private var dressing = 0             // 正在给谁换装
    @State private var table = ""               // 片头报的玩法名
    @State private var friend = Int(ProcessInfo.processInfo.environment["MJ_COVER"] ?? "") ?? 2
    @State private var variant = Pref.lastVariant ?? .sichuanBloodBattle
    @State private var lastDrag: CGSize = .zero
    @State private var lastMagnify: CGFloat = 1
    @AppStorage("renderWidth") private var renderWidth = -1
    @AppStorage("frameRate") private var frameRate = 60
    @AppStorage("coolDown") private var coolDown = true
    @Environment(\.scenePhase) private var phase

    private let env = ProcessInfo.processInfo.environment

    var body: some View {
        ZStack {
            Stage(scene: scene, graphics: Graphics(width: renderWidth, fps: frameRate), calm: controller == nil)
            .ignoresSafeArea()
            // 用整窗坐标：本地坐标会漏掉刘海那侧的安全区，点牌就偏了
            .gesture(SpatialTapGesture(coordinateSpace: .global).onEnded { v in
                scene.view?.wake()
                if let c = controller, let id = scene.tile(at: v.location) { c.tapTile(id) }
            })
            .simultaneousGesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .onChanged { v in
                        guard controller != nil else { return }
                        scene.view?.wake()
                        let screen = scene.view?.bounds.size ?? UIScreen.main.bounds.size
                        if scene.washing {
                            scene.rub([Float(v.location.x / screen.width), Float(v.location.y / screen.height)], aspect: Float(screen.width / screen.height))
                            return
                        }
                        scene.orbit(dx: Float(v.translation.width - lastDrag.width), dy: Float(v.translation.height - lastDrag.height))
                        lastDrag = v.translation
                    }
                    .onEnded { v in
                        lastDrag = .zero
                        scene.dropFree()
                        if let c = controller, case .dice = c.phase { c.flickDice([Float(v.predictedEndTranslation.width / 260), Float(-v.predictedEndTranslation.height / 260)]); return }
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { v in
                        guard controller != nil else { return }
                        scene.zoom(Float(v.magnification / lastMagnify))
                        lastMagnify = v.magnification
                    }
                    .onEnded { _ in lastMagnify = 1 }
            )
            .accessibilityHidden(panel != nil || splash)

            // 暖灯和压暗：从“点一下”那屏一直亮到大厅，中间不断
            if ready, controller == nil, !walking, env["MJ_NOUI"] == nil { HomeShade().transition(.opacity) }
            if let c = controller, env["MJ_CLEAN"] == nil {          // MJ_CLEAN：拍人物时牌局界面也不要
                FitScale { HUDView(controller: c, onExit: { leaveTable() }, onSettings: { panel = .settings }, onAgain: again) }
                    .transition(.opacity)
            } else if walking {
                if let beat { IntroView(beat: beat, mode: table, foes: foes).transition(.opacity) }
                FitScale { skipButton }.transition(.opacity)
            } else if ready, gate, !splash {
                StartGate(onTap: begin).transition(.opacity)
            } else if ready, !gate, env["MJ_NOUI"] == nil {          // MJ_NOUI：拍宣传图时不要界面
                FitScale {
                    HomeOverlay(seat: friend, variant: $variant, headAt: { s in scene.headOnScreen(s) }, onTurn: { d in if panel == nil { speak(d) } },
                                onStart: { sit(RuleOptions.apply(to: .preset(variant))) }, onOpen: { $0 == .wardrobe ? dress(0) : open($0) }, onTune: { tuning = variant; open(.play) })
                }
                    // 开面板时主页留着，只是淡掉；拆了重建会空几帧，看着像闪了一下
                    .opacity(panel == nil ? 1 : 0).allowsHitTesting(panel == nil).accessibilityHidden(panel != nil)
                    .transition(.opacity)
            }

            // 关掉时先淡出再卸下（shown 比 panel 晚一点清空），不会一下子没了、空几帧才见主页
            if let p = panel ?? shown {
                Group { panelBack(p); FitScale { panelView(p) } }
                    .opacity(panel == nil ? 0 : 1).allowsHitTesting(panel != nil).accessibilityHidden(panel == nil)
                    .transition(.opacity)
            }

            if let curtain { curtain.ignoresSafeArea().transition(.opacity) }
            if splash {
                SplashView(ready: ready, onLeave: { scene.showCover(friend, animated: false); if gate { scene.lounge?.pushIn() } }) {
                    splash = false
                    if env["MJ_AUTO"] != nil {          // 调试：自动点“开始”，再自动开局
                        Task {
                            try? await Task.sleep(for: .seconds(4)); begin()
                            try? await Task.sleep(for: .seconds(4)); sit(RuleOptions.apply(to: .preset(variant)))
                        }
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.28), value: panel)
        .onChange(of: panel) { _, p in
            if p != nil { shown = p } else { Task { try? await Task.sleep(for: .seconds(0.32)); if panel == nil { shown = nil } } }
        }
        .animation(.easeInOut(duration: 0.4), value: controller == nil)
        .animation(.easeOut(duration: 0.35), value: gate)
        .background(Color.black)
        // 牌桌上：底边往上划要划两次才回桌面（藏起白条的话系统就不给这个保护，所以打牌时留着它，只是变暗）
        .persistentSystemOverlays(controller == nil ? .hidden : .automatic)
        .defersSystemGestures(on: controller == nil ? [] : .bottom)
        .onChange(of: phase) { _, p in
            switch p {
            case .active: SoundEngine.shared.resume(); link.probe()          // 回到前台先看看连接还活着没有
            case .background: SoundEngine.shared.pause()          // 切到后台就安静，不占音频
            default: break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).receive(on: DispatchQueue.main)) { _ in cool() }
        .onChange(of: coolDown) { cool() }
        .task(id: link.room.map { "\($0.code)\($0.playing)" }) { await followRoom() }
        .task {
            SoundEngine.shared.start()
            if env["MJ_FPS"] != nil { scene.logFrames = true }                    // 调试：主页也打印帧率
            if let v = env["MJ_PLAY"], let id = VariantID(rawValue: v) {          // 调试：直接开局
                splash = false; gate = false
                await scene.buildRoom()
                ready = true                                                      // 不管怎么进来的，离桌后主页都要能用
                if env["MJ_WALK"] != nil { await scene.startLobby(); try? await Task.sleep(for: .seconds(4)) }      // 调试：从茶几走过去
                if let t = env["MJ_SOAK"].flatMap(Double.init) { Task { await soak(preset(id), step: t) } } else { sit(preset(id)) }
                return
            }
            try? await Task.sleep(for: .seconds(0.1))
            await scene.buildRoom()
            scene.cover = friend
            if env["MJ_ONLINE"] != nil || env["MJ_PANEL"] != nil || RoomLink.unfinished { gate = false }      // 直接回桌、调试：不等点击
            await scene.startLobby(attract: gate)
            // 着色器多半一两秒就好，等它一下，免得人物当面换样子；超过两秒半就不等了
            for _ in 0..<50 where !RealCharacter.dressed { try? await Task.sleep(for: .seconds(0.05)) }
            ready = true
            if RoomLink.unfinished, env["MJ_ONLINE"] == nil, env["MJ_PANEL"] == nil { panel = .online; link.connect() }      // 上次没打完，直接回桌
            if let o = env["MJ_ONLINE"] {                                         // 调试：create:玩法 开房；join:文件 读房号加入
                splash = false
                panel = .online
                link.connect()
                while link.state != .online { try? await Task.sleep(for: .seconds(0.2)) }
                let part = o.split(separator: ":", maxSplits: 1).map(String.init)
                if part[0] == "create", let v = VariantID(rawValue: part[1]) {
                    link.send(.create(rules: preset(v), handWash: env["MJ_WASH"] == "1"))
                    while link.room == nil { try? await Task.sleep(for: .seconds(0.1)) }
                    if let f = env["MJ_CODE"] { try? link.room!.code.write(toFile: f, atomically: true, encoding: .utf8) }
                    let need = env["MJ_NEED"].flatMap(Int.init) ?? 2
                    while (link.room?.seats.filter { !$0.empty }.count ?? 9) < need { try? await Task.sleep(for: .seconds(0.2)) }
                    try? await Task.sleep(for: .seconds(2))
                    link.send(.start)
                } else if part[0] == "join" {
                    while true { if let c = try? String(contentsOfFile: part[1], encoding: .utf8), c.count == 6 { link.send(.join(code: c)); break }; try? await Task.sleep(for: .seconds(0.3)) }
                }
                return
            }
            if let p = env["MJ_PANEL"] {                                          // 调试：直接打开某个面板
                splash = false
                if p == "home" { return }
                open(["play": .play, "online": .online, "friend": .friend, "profile": .profile, "rules": .rules, "settings": .settings, "wardrobe": .wardrobe][p] ?? .play)
            }
        }
    }

    /// 调试：MJ_ROUNDS 指定打几局。
    private func preset(_ v: VariantID) -> RuleSet { var r = RuleSet.preset(v); r.rounds = env["MJ_ROUNDS"].flatMap(Int.init); return r }
    /// 机身发烫就降档：先降分辨率、最多 60 帧，再烫只留六成。
    private func cool() {
        let k: CGFloat
        switch ProcessInfo.processInfo.thermalState {
        case .fair: k = 0.88          // 刚有点温就先收一点，别等烫了再说
        case .serious: k = 0.75
        case .critical: k = 0.6
        default: k = 1
        }
        scene.view?.throttle = coolDown ? k : 1
        scene.view?.apply()
    }

    /// 点了屏幕：镜头让到一边，功能一个个浮出来。
    private func begin() {
        guard gate else { return }
        SoundEngine.shared.play(.clack, volume: 0.7)
        scene.lounge?.attract = false
        scene.lounge?.greet(friend)
        Task { try? await Task.sleep(for: .seconds(0.85)); gate = false }
    }
    /// 片头字幕：单机是三位牌友，联机是真人就写他的名字。
    private var foes: [Int: (name: String, line: String)] {
        var r: [Int: (name: String, line: String)] = [:]
        let room = link.room
        for s in 1..<4 {
            let f = Friend.at(s)
            if let room, room.playing, s < room.seats.count, !room.seats[s].isBot { r[s] = (room.seats[s].name, "你的好友。上了桌，可不讲情面。") }
            else if let room, room.playing, s < room.seats.count { r[s] = (room.seats[s].name, "电脑。不会手下留情。") }
            else { r[s] = (f.name, "“\(f.line)”") }
        }
        return r
    }

    private func open(_ p: Panel) {
        panel = p
        if p != .wardrobe { scene.focusLounge(p == .profile ? 0 : p == .friend ? friend : nil) }
    }
    private func close() {
        scene.lounge?.facing = nil; scene.lounge?.near = false
        scene.focusLounge(nil)
        panel = nil
    }
    /// 去换装：s 是给谁换。
    private func dress(_ s: Int) { dressing = s; open(.wardrobe) }
    /// 大厅里轮到下一位开口：他朝你看一眼，点个头。
    private func speak(_ d: Int) { friend = (friend - 1 + d + 3) % 3 + 1; scene.showCover(friend) }
    /// 换一位牌友当封面。
    private func turn(_ d: Int) {
        friend = (friend - 1 + d + 3) % 3 + 1
        scene.showCover(friend)
        if panel == .friend { scene.focusLounge(friend) }
        SoundEngine.shared.play(.tileSlide, volume: 0.6)
    }

    /// 房间一开打就入座。之前是碰上“正忙着”就放弃，后面再也不试，人就卡在主页了；现在会一直等到能坐下为止。
    private func followRoom() async {
        while !Task.isCancelled {
            guard let r = link.room, r.playing else { return }
            if let c = controller, c.link != nil { return }
            if let c = controller { await c.shutdown(); controller = nil }
            if walking { scene.lounge?.skip() }
            if !walking, curtain == nil, ready { sit(r.rules, online: true); return }
            try? await Task.sleep(for: .seconds(0.1))
        }
    }
    /// 联机时按座位把四个人换上。
    private func castRoom() async {
        guard let r = link.room else { return }
        await withTaskGroup(of: Void.self) { g in
            for s in 0..<4 {
                let l = s == 0 ? link.look : r.seats[s].look.flatMap { Guise(wire: $0) ?? Persona.find($0).map { Guise(who: $0.id) } }
                if let l, scene.looks[s] != l { g.addTask { @MainActor in await scene.recast(s, l) } }
            }
        }
    }
    /// 总账看完：单机再来一场；联机回房间，凑齐了接着开。
    private func again() {
        guard let c = controller else { return }
        if c.link == nil { c.nextHand() } else { leaveTable(keepRoom: true) }
    }

    private func sit(_ r: RuleSet) { sit(r, online: false) }
    private func sit(_ r: RuleSet, online: Bool) {
        guard controller == nil, curtain == nil, !walking else { return }
        if env["MJ_PLAY"] == nil, !online { Pref.lastVariant = r.variant; variant = r.variant }
        UIApplication.shared.isIdleTimerDisabled = true     // 打牌时不自动锁屏
        table = r.variant.short; beat = nil
        if online {                                              // 联机不走过去了，四台手机一起直接上桌，谁也不等谁
            walking = true
            withAnimation(.easeIn(duration: 0.2)) { curtain = Flat.night }
            Task {
                try? await Task.sleep(for: .seconds(0.22))
                panel = nil
                await castRoom()
                scene.setTable(hand: link.room?.handWash ?? false)
                scene.leaveLobby()
                scene.turnRoom(link.room?.mySeat ?? 0)
                let c = GameController(rules: r, scene: scene, link: link)
                controller = c
                walking = false
                c.start()
                try? await Task.sleep(for: .seconds(0.15))
                withAnimation(.easeOut(duration: 0.35)) { curtain = nil }
            }
            return
        }
        withAnimation(.easeInOut(duration: 0.45)) { walking = true; panel = nil }
        Task {
            let hand = online ? link.room?.handWash ?? false : Pref.handWash
            if env["MJ_PLAY"] != nil, env["MJ_WALK"] == nil { scene.setTable(hand: hand); scene.leaveLobby() } else { await scene.goToTable(hand: hand) { b in withAnimation(.easeOut(duration: 0.2)) { beat = b } } }
            let c = GameController(rules: r, scene: scene, link: online ? link : nil)
            controller = c
            withAnimation(.easeInOut(duration: 0.5)) { walking = false }
            c.start()
        }
    }
    /// 等不及看他们走过去，点一下直接开打。
    private var skipButton: some View {
        Button {
            withAnimation(.easeIn(duration: 0.18)) { curtain = Flat.night }
            Task {
                try? await Task.sleep(for: .seconds(0.2))
                scene.lounge?.skip()
                try? await Task.sleep(for: .seconds(0.35))
                withAnimation(.easeOut(duration: 0.35)) { curtain = nil }
            }
        } label: {
            HStack(spacing: 6) { Text("跳过"); Image(systemName: "forward.end.fill") }.font(.system(size: 15, weight: .bold)).padding(.horizontal, 20).frame(height: 46)
        }
        .buttonStyle(GlassButtonStyle(radius: 23))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.bottom, 44)
    }

    private func leaveTable(keepRoom: Bool = false) {
        guard let c = controller, curtain == nil else { return }
        if c.link != nil, !keepRoom { link.leaveRoom() }          // 先告诉服务器，别让别人等我收拾
        withAnimation(.easeIn(duration: 0.28)) { curtain = Flat.night }
        UIApplication.shared.isIdleTimerDisabled = false
        Task {
            try? await Task.sleep(for: .seconds(0.32))
            await c.shutdown()
            controller = nil
            panel = nil
            scene.cover = friend
            await scene.restoreCast()
            await scene.startLobby()
            if keepRoom, link.room != nil { panel = .online }
            withAnimation(.easeOut(duration: 0.45)) { curtain = nil }
        }
    }

    /// 调试压测：从茶几走去牌桌，走到不同地方点跳过，坐下一会儿就离桌，来回十二趟。
    private func soak(_ r: RuleSet, step: Double) async {
        for k in 1...12 {
            let t0 = Date()
            func since() -> Double { Date().timeIntervalSince(t0) }
            if controller == nil, !walking { sit(r) }
            let cut = Double(k) * step
            while controller == nil {                      // 第 12 趟不跳过，完整走完
                if k < 12, since() > cut { scene.lounge?.skip() }
                try? await Task.sleep(for: .seconds(0.05))
                if since() > 40 { debugLog("MJ SOAK 第 \(k) 趟卡住了"); return }
            }
            let seated = since()
            try? await Task.sleep(for: .seconds(Double.random(in: 0.2...4)))
            let t1 = Date()
            leaveTable()
            while controller != nil || curtain != nil { try? await Task.sleep(for: .seconds(0.05)); if Date().timeIntervalSince(t1) > 25 { break } }
            let ok = controller == nil && curtain == nil && ready && panel == nil && scene.lounge != nil
            debugLog(String(format: "MJ LEAVE 第 %d 趟 入座 %.1f 秒 回主页 %.1f 秒 功能%@", k, seated, Date().timeIntervalSince(t1), ok ? "正常" : "没出来"))
            try? await Task.sleep(for: .seconds(0.6))
        }
        debugLog("MJ SOAK DONE")
    }

    @ViewBuilder
    private func panelBack(_ p: Panel) -> some View {
        if p != .friend, p != .profile, p != .wardrobe {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true).transition(.opacity)
        }
    }

    @ViewBuilder
    private func panelView(_ p: Panel) -> some View {
        if p == .friend {
            FriendCard(seat: friend, onNext: turn, onChange: { dress(friend) }, onClose: close)
        } else if p == .profile {
            ProfileView(onName: { n in Task { await scene.setNameplate(n) } }, onDress: { dress(0) }, onClose: close)
        } else if p == .wardrobe {
            WardrobeView(scene: scene, seat: $dressing, onClose: close)
        } else {
            ZStack {
                Group {
                    switch p {
                    case .play: PlayPanel(start: tuning, onStart: { tuning = nil; sit($0) }, onClose: { tuning = nil; close() })
                    case .online: OnlinePanel(link: link, onClose: close, variant: variant)
                    case .rules: RulesPanel(onClose: close)
                    default: SettingsPanel(onClose: close) { controller?.applyPreferences() ?? SoundEngine.shared.applySettings() }
                    }
                }
                .padding(.horizontal, 22).padding(.vertical, 12)
                .frame(maxWidth: 800, maxHeight: 520)
            }
        }
    }
}
