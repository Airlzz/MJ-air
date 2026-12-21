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

enum Panel: Equatable { case play, online, friends, record, rules, settings }

/// 全程只有一间棋牌室：主页、牌局都在同一个 3D 场景里，换的只是镜头和上面那层界面。
struct RootView: View {
    @State private var scene = TableScene()
    @State private var controller: GameController?
    @State private var panel: Panel?
    @State private var ready = false
    @State private var splash = true
    @State private var leaving = false
    @State private var friend = 1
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
            .gesture(SpatialTapGesture().targetedToAnyEntity().onEnded { v in tap(v.entity) })
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { v in
                        scene.orbit(dx: Float(v.translation.width - lastDrag.width), dy: Float(v.translation.height - lastDrag.height))
                        lastDrag = v.translation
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
            .accessibilityHidden(panel != nil || splash)

            if let c = controller {
                HUDView(controller: c, onExit: leaveTable, onSettings: { panel = .settings })
                    .transition(.opacity)
            } else if ready, panel == nil {
                HomeOverlay(onProfile: { panel = .settings })
                    .transition(.opacity)
            }

            if let p = panel { panelView(p).transition(.opacity.combined(with: .scale(scale: 0.96))) }

            if leaving {
                Color.black.ignoresSafeArea().transition(.opacity)
            }
            if splash {
                SplashView(ready: ready, onLeave: { scene.raiseMenu() }) { splash = false }
            }
        }
        .animation(.easeInOut(duration: 0.28), value: panel)
        .animation(.easeInOut(duration: 0.4), value: controller == nil)
        .background(Color.black)
        .task {
            SoundEngine.shared.start()
            if let v = env["MJ_PLAY"], let id = VariantID(rawValue: v) {          // 调试：直接开局
                splash = false
                await scene.buildRoom()
                sit(.preset(id))
                return
            }
            try? await Task.sleep(for: .seconds(0.1))
            await scene.buildRoom()
            await scene.startLobby()
            ready = true
            if let p = env["MJ_PANEL"] {                                          // 调试：直接打开某个面板
                splash = false
                scene.raiseMenu()
                open(["play": .play, "online": .online, "friends": .friends, "record": .record, "rules": .rules, "settings": .settings][p] ?? .play)
            }
        }
    }

    private func tap(_ e: Entity) {
        if let c = controller { if let id = scene.tileID(from: e) { c.tapTile(id) }; return }
        guard panel == nil, !splash else { return }
        Task {
            guard let k = await scene.tapMenu(e.name) else { return }
            switch k {
            case .sit: quickStart()
            case .play: open(.play)
            case .online: open(.online)
            case .friends: open(.friends)
            case .record: open(.record)
            case .rules: open(.rules)
            case .settings: open(.settings)
            }
        }
    }

    private func open(_ p: Panel) {
        panel = p
        if p == .friends { friend = 1; scene.focus(1) }
    }

    /// 打过就直接坐下开上次那种；没打过先去挑玩法。
    private func quickStart() {
        if let v = Pref.lastVariant { sit(RuleOptions.apply(to: .preset(v))) } else { open(.play) }
    }

    private func sit(_ r: RuleSet) {
        guard controller == nil else { return }
        if env["MJ_PLAY"] == nil { Pref.lastVariant = r.variant }
        panel = nil
        scene.leaveLobby()
        let c = GameController(rules: r, scene: scene)
        controller = c
        c.start()
        UIApplication.shared.isIdleTimerDisabled = true     // 打牌时不自动锁屏
    }

    private func leaveTable() {
        guard let c = controller, !leaving else { return }
        withAnimation(.easeInOut(duration: 0.3)) { leaving = true }
        UIApplication.shared.isIdleTimerDisabled = false
        Task {
            try? await Task.sleep(for: .seconds(0.3))
            await c.shutdown()
            controller = nil
            panel = nil
            await scene.startLobby()
            scene.raiseMenu()
            withAnimation(.easeInOut(duration: 0.5)) { leaving = false }
        }
    }

    @ViewBuilder
    private func panelView(_ p: Panel) -> some View {
        let close = { panel = nil; scene.unfocus() }
        if p == .friends {
            FriendCard(seat: friend, onNext: { d in
                friend = (friend - 1 + d + 3) % 3 + 1
                scene.focus(friend)
            }, onClose: close)
        } else {
            ZStack {
                Color.black.opacity(0.45).ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true)
                Group {
                    switch p {
                    case .play: PlayPanel(onStart: sit, onClose: close)
                    case .online: OnlinePanel(onClose: close, onPractice: { panel = .play })
                    case .record: RecordPanel(onClose: close)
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
