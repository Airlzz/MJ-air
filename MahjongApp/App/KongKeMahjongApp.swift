import SwiftUI
import MahjongCore

@main
struct KongKeMahjongApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    enum Screen: Equatable {
        case home
        case pickVariant
        case game(RuleSet)
    }
    @State private var screen: Screen = {
        // 调试：启动时带环境变量 MJ_PLAY=玩法 就直接开局自动打（正常点图标打开不会有）
        if let v = ProcessInfo.processInfo.environment["MJ_PLAY"], let id = VariantID(rawValue: v) { return .game(.preset(id)) }
        return .home
    }()

    var body: some View {
        ZStack {
            switch screen {
            case .home:
                HomeView { screen = .pickVariant }
                    .transition(.opacity)
            case .pickVariant:
                MenuView(onStart: { screen = .game($0) }, onBack: { screen = .home })
                    .transition(.opacity)
            case .game(let r):
                GameView(rules: r) { screen = .home }
                    .transition(.opacity)
                    .id(r)
            }
        }
        .animation(.easeInOut(duration: 0.45), value: screen)
    }
}
