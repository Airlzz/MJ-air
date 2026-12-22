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
    @State private var curtain: Color?          // 入座、离桌时的幕布，用封面的颜色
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
                        if controller == nil, panel == nil, !splash, abs(v.translation.width) > 40 { turn(v.translation.width < 0 ? 1 : -1) }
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
            } else if ready, panel == nil {
                FitScale {
                    HomeOverlay(seat: friend, variant: $variant, onTurn: turn,
                                onStart: { sit(RuleOptions.apply(to: .preset(variant))) }, onOpen: open)
                }
                    .transition(.opacity)
            }

            if let p = panel { panelBack(p); FitScale { panelView(p) }.transition(.opacity.combined(with: .scale(scale: 0.96))) }

            if let curtain { curtain.ignoresSafeArea().transition(.opacity) }
            if splash {
                SplashView(ready: ready, onLeave: { scene.showCover(friend, animated: false) }) { splash = false }
            }
        }
        .animation(.easeInOut(duration: 0.28), value: panel)
        .animation(.easeInOut(duration: 0.4), value: controller == nil)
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
                splash = false
                await scene.buildRoom()
                ready = true                                                      // 不管怎么进来的，离桌后主页都要能用
                sit(.preset(id))
                if let t = env["MJ_SOAK"].flatMap(Double.init) { Task { await soak(.preset(id), step: t) } }
                return
            }
            try? await Task.sleep(for: .seconds(0.1))
            await scene.buildRoom()
            scene.cover = friend
            await scene.startLobby()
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

    private func open(_ p: Panel) {
        panel = p
        if p == .profile { scene.showCover(0) }
    }
    private func close() {
        if panel == .profile { scene.showCover(friend) }
        panel = nil
    }
    /// 换一位牌友当封面。
    private func turn(_ d: Int) {
        friend = (friend - 1 + d + 3) % 3 + 1
        scene.showCover(friend)
        SoundEngine.shared.play(.tileSlide, volume: 0.6)
    }

    private func sit(_ r: RuleSet) { sit(r, online: false) }
    private func sit(_ r: RuleSet, online: Bool) {
        guard controller == nil, curtain == nil else { return }
        if env["MJ_PLAY"] == nil, !online { Pref.lastVariant = r.variant; variant = r.variant }
        UIApplication.shared.isIdleTimerDisabled = true     // 打牌时不自动锁屏
        withAnimation(.easeIn(duration: 0.28)) { curtain = Color(uiColor: Cover.all[friend].wall) }
        Task {
            try? await Task.sleep(for: .seconds(0.32))
            panel = nil
            scene.setTable(hand: online ? link.room?.handWash ?? false : Pref.handWash)
            scene.leaveLobby()
            let c = GameController(rules: r, scene: scene, link: online ? link : nil)
            controller = c
            c.start()
            try? await Task.sleep(for: .seconds(0.45))
            withAnimation(.easeOut(duration: 0.45)) { curtain = nil }
        }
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
        withAnimation(.easeIn(duration: 0.28)) { curtain = Color(uiColor: Cover.all[friend].wall) }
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

    /// 调试压测：坐下 → 过一阵离桌 → 再坐下，把开局每个阶段都离一遍，记录要多久才回到主页。
    private func soak(_ r: RuleSet, step: Double) async {
        for k in 1...12 {
            try? await Task.sleep(for: .seconds(Double(k) * step))
            let t0 = Date()
            leaveTable()
            while controller != nil || curtain != nil { try? await Task.sleep(for: .seconds(0.05)); if Date().timeIntervalSince(t0) > 25 { break } }
            debugLog("MJ LEAVE 第 \(k) 次，坐了 \(Double(k) * step) 秒，回主页用 \(String(format: "%.1f", Date().timeIntervalSince(t0))) 秒，功能 \(controller == nil && curtain == nil && ready && panel == nil ? "正常" : "没出来")")
            try? await Task.sleep(for: .seconds(0.6))
            sit(r)
            while controller == nil { try? await Task.sleep(for: .seconds(0.05)) }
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
