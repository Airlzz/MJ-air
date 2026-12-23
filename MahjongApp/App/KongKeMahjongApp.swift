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
                .persistentSystemOverlays(.hidden)
                .preferredColorScheme(.dark)
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
    }
}

enum Panel: Equatable { case play, online, friend, profile, rules, settings }

/// 全程只有一间棋牌室：主页、牌局都在同一个 3D 场景里，换的只是镜头和上面那层界面。
struct RootView: View {
    @State private var scene = TableScene()
    @State private var controller: GameController?
    @State private var link = RoomLink()
    @State private var panel: Panel?
    @State private var ready = false
    @State private var splash = true
    @State private var curtain: Color?          // 离桌、跳过时的幕布
    @State private var walking = false          // 四个人正从茶几走去牌桌
    @State private var beat: IntroBeat?         // 片头演到哪了
    @State private var gate = true              // 还没点“开始”：画面上只有房间和人
    @State private var table = ""               // 片头报的玩法名
    @State private var friend = Int(ProcessInfo.processInfo.environment["MJ_COVER"] ?? "") ?? 2
    @State private var variant = Pref.lastVariant ?? .sichuanBloodBattle
    @State private var lastDrag: CGSize = .zero
    @State private var lastMagnify: CGFloat = 1
    @AppStorage("renderWidth") private var renderWidth = 0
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
                if let c = controller, let id = scene.tile(at: v.location) { c.tapTile(id) }
            })
            .simultaneousGesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .onChanged { v in
                        guard controller != nil else { return }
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
                        if let c = controller, case .dice = c.phase { c.flickDice([Float(v.predictedEndTranslation.width / 260), Float(-v.predictedEndTranslation.height / 260)]); return }
                        if controller == nil, panel == nil, !splash, !gate, abs(v.translation.width) > 40 { turn(v.translation.width < 0 ? 1 : -1) }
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

            if let c = controller {
                FitScale { HUDView(controller: c, onExit: leaveTable, onSettings: { panel = .settings }) }
                    .transition(.opacity)
            } else if walking {
                if let beat { IntroView(beat: beat, mode: table, foes: foes).transition(.opacity) }
                FitScale { skipButton }.transition(.opacity)
            } else if ready, gate, !splash {
                StartGate(onTap: begin).transition(.opacity)
            } else if ready, !gate, panel == nil, env["MJ_NOUI"] == nil {          // MJ_NOUI：拍宣传图时不要界面
                HomeShade().transition(.opacity)
                FitScale {
                    HomeOverlay(seat: friend, variant: $variant, onTurn: turn,
                                onStart: { sit(RuleOptions.apply(to: .preset(variant))) }, onOpen: open)
                }
                    .transition(.opacity)
            }

            if let p = panel { panelBack(p); FitScale { panelView(p) }.transition(.opacity.combined(with: .scale(scale: 0.96))) }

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
        .animation(.easeInOut(duration: 0.4), value: controller == nil)
        .animation(.easeOut(duration: 0.35), value: gate)
        .background(Color.black)
        .onChange(of: phase) { _, p in
            switch p {
            case .active: SoundEngine.shared.resume()
            case .background: SoundEngine.shared.pause()          // 切到后台就安静，不占音频
            default: break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).receive(on: DispatchQueue.main)) { _ in cool() }
        .onChange(of: coolDown) { cool() }
        .onChange(of: link.room.flatMap { $0.playing ? $0.code : nil }) { _, code in if code != nil { sitOnline() } }
        .task {
            SoundEngine.shared.start()
            if env["MJ_FPS"] != nil { scene.logFrames = true }                    // 调试：主页也打印帧率
            if let v = env["MJ_PLAY"], let id = VariantID(rawValue: v) {          // 调试：直接开局
                splash = false; gate = false
                await scene.buildRoom()
                ready = true                                                      // 不管怎么进来的，离桌后主页都要能用
                if env["MJ_WALK"] != nil { await scene.startLobby(); try? await Task.sleep(for: .seconds(4)) }      // 调试：从茶几走过去
                if let t = env["MJ_SOAK"].flatMap(Double.init) { Task { await soak(.preset(id), step: t) } } else { sit(.preset(id)) }
                return
            }
            try? await Task.sleep(for: .seconds(0.1))
            await scene.buildRoom()
            scene.cover = friend
            if env["MJ_ONLINE"] != nil || env["MJ_PANEL"] != nil || RoomLink.unfinished { gate = false }      // 直接回桌、调试：不等点击
            await scene.startLobby(attract: gate)
            ready = true
            if RoomLink.unfinished, env["MJ_ONLINE"] == nil, env["MJ_PANEL"] == nil { panel = .online; link.connect() }      // 上次没打完，直接回桌
            if let o = env["MJ_ONLINE"] {                                         // 调试：create:玩法 开房；join:文件 读房号加入
                splash = false
                panel = .online
                link.connect()
                while link.state != .online { try? await Task.sleep(for: .seconds(0.2)) }
                let part = o.split(separator: ":", maxSplits: 1).map(String.init)
                if part[0] == "create", let v = VariantID(rawValue: part[1]) {
                    link.send(.create(rules: .preset(v), handWash: env["MJ_WASH"] == "1"))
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
                open(["play": .play, "online": .online, "friend": .friend, "profile": .profile, "rules": .rules, "settings": .settings][p] ?? .play)
            }
        }
    }

    /// 机身发烫就降档：先降分辨率、最多 60 帧，再烫只留六成。
    private func cool() {
        let k: CGFloat
        switch ProcessInfo.processInfo.thermalState {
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
            let f = Friend.all[s]!
            if let room, room.playing, s < room.seats.count, !room.seats[s].isBot { r[s] = (room.seats[s].name, "你的好友，今天是你的敌人。") }
            else if let room, room.playing, s < room.seats.count { r[s] = (room.seats[s].name, "电脑。不会手下留情。") }
            else { r[s] = (f.name, "“\(f.line)”") }
        }
        return r
    }

    private func open(_ p: Panel) {
        panel = p
        scene.focusLounge(p == .profile ? 0 : p == .friend ? friend : nil)
    }
    private func close() {
        scene.focusLounge(nil)
        panel = nil
    }
    /// 换一位牌友当封面。
    private func turn(_ d: Int) {
        friend = (friend - 1 + d + 3) % 3 + 1
        scene.showCover(friend)
        if panel == .friend { scene.focusLounge(friend) }
        SoundEngine.shared.play(.tileSlide, volume: 0.6)
    }

    private func sit(_ r: RuleSet) { sit(r, online: false) }
    private func sit(_ r: RuleSet, online: Bool) {
        guard controller == nil, curtain == nil, !walking else { return }
        if env["MJ_PLAY"] == nil, !online { Pref.lastVariant = r.variant; variant = r.variant }
        UIApplication.shared.isIdleTimerDisabled = true     // 打牌时不自动锁屏
        table = r.variant.short; beat = nil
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

    /// 联机房开打了就入座；已经坐在另一间房的桌上，先收掉那一桌。
    private func sitOnline() {
        Task {
            while curtain != nil { try? await Task.sleep(for: .seconds(0.1)) }
            guard let r = link.room, r.playing else { return }
            if let c = controller {
                guard c.link != nil else { return }
                await c.shutdown()
                controller = nil
                link.resync()
            }
            sit(r.rules, online: true)
        }
    }

    private func leaveTable() {
        guard let c = controller, curtain == nil else { return }
        withAnimation(.easeIn(duration: 0.28)) { curtain = Flat.night }
        UIApplication.shared.isIdleTimerDisabled = false
        Task {
            try? await Task.sleep(for: .seconds(0.32))
            await c.shutdown()
            if c.link != nil { link.leaveRoom() }
            controller = nil
            panel = nil
            scene.cover = friend
            await scene.startLobby()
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
        if p != .friend, p != .profile {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true).transition(.opacity)
        }
    }

    @ViewBuilder
    private func panelView(_ p: Panel) -> some View {
        if p == .friend {
            FriendCard(seat: friend, onNext: turn, onClose: close)
        } else if p == .profile {
            ProfileView(onName: { n in Task { await scene.setNameplate(n) } }, onClose: close)
        } else {
            ZStack {
                Group {
                    switch p {
                    case .play: PlayPanel(onStart: sit, onClose: close)
                    case .online: OnlinePanel(link: link, onClose: close, variant: variant)
                    case .rules: RulesPanel(onClose: close)
                    default: SettingsPanel(onClose: close) { controller?.applyPreferences() ?? SoundEngine.shared.applySettings() }
                    }
                }
                .padding(.horizontal, 22).padding(.vertical, 12)
                .frame(maxWidth: 860, maxHeight: 560)
            }
        }
    }
}
