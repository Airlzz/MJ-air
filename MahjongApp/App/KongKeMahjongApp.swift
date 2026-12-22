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
        }
    }
}

enum Panel: Equatable { case play, online, friend, profile, rules, settings }

/// 全程只有一间棋牌室：主页、牌局都在同一个 3D 场景里，换的只是镜头和上面那层界面。
struct RootView: View {
    @State private var scene = TableScene()
    @State private var controller: GameController?
    @State private var panel: Panel?
    @State private var ready = false
    @State private var splash = true
    @State private var curtain: Color?          // 入座、离桌时的幕布，用封面的颜色
    @State private var friend = Int(ProcessInfo.processInfo.environment["MJ_COVER"] ?? "") ?? 2
    @State private var variant = Pref.lastVariant ?? .sichuanBloodBattle
    @State private var lastDrag: CGSize = .zero
    @State private var lastMagnify: CGFloat = 1
    @AppStorage("quality") private var quality = 1

    private let env = ProcessInfo.processInfo.environment

    var body: some View {
        ZStack {
            RealityView { content in
                scene.setup(content: &content)
                scene.applyQuality(&content, fine: quality == 1)
            } update: { content in
                scene.applyQuality(&content, fine: quality == 1)
            }
            .ignoresSafeArea()
            .gesture(SpatialTapGesture().targetedToAnyEntity().onEnded { v in
                if let c = controller, let id = scene.tileID(from: v.entity) { c.tapTile(id) }
            })
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { v in
                        guard controller != nil else { return }
                        let screen = UIScreen.main.bounds.size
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
                HUDView(controller: c, onExit: leaveTable, onSettings: { panel = .settings })
                    .transition(.opacity)
            } else if ready, panel == nil {
                HomeOverlay(seat: friend, variant: $variant, onTurn: turn,
                            onStart: { sit(RuleOptions.apply(to: .preset(variant))) }, onOpen: open)
                    .transition(.opacity)
            }

            if let p = panel { panelView(p).transition(.opacity.combined(with: .scale(scale: 0.96))) }

            if let curtain { curtain.ignoresSafeArea().transition(.opacity) }
            if splash {
                SplashView(ready: ready, onLeave: { scene.showCover(friend, animated: false) }) { splash = false }
            }
        }
        .animation(.easeInOut(duration: 0.28), value: panel)
        .animation(.easeInOut(duration: 0.4), value: controller == nil)
        .background(Color.black)
        .task {
            SoundEngine.shared.start()
            if env["MJ_FPS"] != nil { scene.logFrames = true }                    // 调试：主页也打印帧率
            if let v = env["MJ_PLAY"], let id = VariantID(rawValue: v) {          // 调试：直接开局
                splash = false
                await scene.buildRoom()
                sit(.preset(id))
                return
            }
            try? await Task.sleep(for: .seconds(0.1))
            await scene.buildRoom()
            scene.cover = friend
            await scene.startLobby()
            ready = true
            if let p = env["MJ_PANEL"] {                                          // 调试：直接打开某个面板
                splash = false
                if p == "home" { return }
                open(["play": .play, "online": .online, "friend": .friend, "profile": .profile, "rules": .rules, "settings": .settings][p] ?? .play)
            }
        }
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

    private func sit(_ r: RuleSet) {
        guard controller == nil, curtain == nil else { return }
        if env["MJ_PLAY"] == nil { Pref.lastVariant = r.variant; variant = r.variant }
        UIApplication.shared.isIdleTimerDisabled = true     // 打牌时不自动锁屏
        withAnimation(.easeIn(duration: 0.28)) { curtain = Color(uiColor: Cover.all[friend].wall) }
        Task {
            try? await Task.sleep(for: .seconds(0.32))
            panel = nil
            scene.setTable(hand: Pref.handWash)
            scene.leaveLobby()
            let c = GameController(rules: r, scene: scene)
            controller = c
            c.start()
            try? await Task.sleep(for: .seconds(0.45))
            withAnimation(.easeOut(duration: 0.45)) { curtain = nil }
        }
    }

    private func leaveTable() {
        guard let c = controller, curtain == nil else { return }
        withAnimation(.easeIn(duration: 0.28)) { curtain = Color(uiColor: Cover.all[friend].wall) }
        UIApplication.shared.isIdleTimerDisabled = false
        Task {
            try? await Task.sleep(for: .seconds(0.32))
            await c.shutdown()
            controller = nil
            panel = nil
            scene.cover = friend
            await scene.startLobby()
            withAnimation(.easeOut(duration: 0.45)) { curtain = nil }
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
                Color.black.opacity(0.35).ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true)
                Group {
                    switch p {
                    case .play: PlayPanel(onStart: sit, onClose: close)
                    case .online: OnlinePanel(onClose: close, onPractice: { panel = .play })
                    case .rules: RulesPanel(onClose: close)
                    default: SettingsPanel(onClose: close) { controller?.applyPreferences() ?? SoundEngine.shared.applySettings() }
                    }
                }
                .padding(.horizontal, 22).padding(.vertical, 12)
                .frame(maxWidth: 860)
            }
        }
    }
}
