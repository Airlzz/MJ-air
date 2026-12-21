import SwiftUI

/// 设置中心。每一项改完立刻生效，牌局中也能打开。
struct SettingsPanel: View {
    var onClose: () -> Void
    var onChange: () -> Void
    enum Tab: String, CaseIterable { case me = "我的", sound = "声音", table = "牌局", view = "画面", about = "关于" }
    @State private var tab: Tab = ProcessInfo.processInfo.environment["MJ_TAB"].flatMap(Tab.init) ?? .sound

    @AppStorage("nickname") private var nickname = "我"
    @AppStorage("sfxOn") private var sfxOn = true
    @AppStorage("voiceOn") private var voiceOn = true
    @AppStorage("ambientOn") private var ambientOn = true
    @AppStorage("sfxVolume") private var sfxVolume = 0.9
    @AppStorage("voiceVolume") private var voiceVolume = 0.9
    @AppStorage("ambientVolume") private var ambientVolume = 0.5
    @AppStorage("dialect") private var dialect = "auto"
    @AppStorage("pace") private var pace = 1
    @AppStorage("oneTap") private var oneTap = false
    @AppStorage("showWaits") private var showWaits = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("quality") private var quality = 1
    @AppStorage("cameraMode") private var cameraMode = CameraMode.lookUp.rawValue
    @State private var asking = false

    private var snapshot: String { "\(nickname)\(sfxOn)\(voiceOn)\(ambientOn)\(sfxVolume)\(voiceVolume)\(ambientVolume)\(dialect)\(pace)" }

    var body: some View {
        TablePanel(title: "settings", titleText: "设置", onClose: onClose) {
            HStack(alignment: .top, spacing: 22) {
                VStack(spacing: 7) {
                    ForEach(Tab.allCases, id: \.self) { t in
                        let on = t == tab
                        Button { tab = t } label: { Text(t.rawValue).font(.system(size: 16, weight: .heavy)).foregroundStyle(on ? .white : Paint.ink).frame(width: 92, height: 38) }
                            .buttonStyle(TileButtonStyle(depth: 5, radius: 8, face: on ? Paint.red : Paint.tile, edge: on ? Color(red: 0.44, green: 0.04, blue: 0.10) : Paint.tileEdge))
                            .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 15) { page }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2).padding(.bottom, 18)
                }
                .id(tab)
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(.horizontal, 20)
        }
        .onChange(of: snapshot) { onChange() }
        .alert("恢复默认设置？", isPresented: $asking) {
            Button("恢复", role: .destructive) { Pref.reset(); onChange() }
            Button("取消", role: .cancel) {}
        } message: { Text("昵称和战绩会保留。") }
    }

    @ViewBuilder private var page: some View {
        switch tab {
        case .me:
            line("昵称", "最多 8 个字，显示在牌桌上") {
                TextField("我", text: $nickname).font(.system(size: 17, weight: .bold)).foregroundStyle(Paint.ink).tint(Paint.red)
                    .environment(\.colorScheme, .light).submitLabel(.done)
                    .padding(.horizontal, 12).frame(width: 190, height: 38).modifier(TileShape(depth: 4, radius: 8))
                    .onChange(of: nickname) { if nickname.count > 8 { nickname = String(nickname.prefix(8)) } }
            }
            line("恢复默认", "声音、牌局、画面都改回刚装好的样子") {
                Button { asking = true } label: { Text("恢复").font(.system(size: 15, weight: .bold)).foregroundStyle(Paint.ink).frame(width: 84, height: 36) }.buttonStyle(.tile)
            }
        case .sound:
            volume("牌声", "出牌、骰子、洗牌机", $sfxOn, $sfxVolume)
            volume("报牌", "碰、杠、胡和牌名", $voiceOn, $voiceVolume)
            volume("环境", "棋牌室里远处的动静", $ambientOn, $ambientVolume)
            line("口音", "跟玩法走：广东、港式说粤语，台湾用台湾腔") { TileChoice(options: [("auto", "跟玩法走"), ("zh-CN", "普通话"), ("zh-HK", "粤语")], pick: $dialect) }
        case .table:
            line("节奏", "牌友想牌和动作的快慢") { TileChoice(options: [(0, "慢慢打"), (1, "平常"), (2, "利索点")], pick: $pace) }
            line("出牌", oneTap ? "点一下就打出去，小心手滑" : "第一下抽起来，第二下打出去") { TileChoice(options: [(false, "点两下"), (true, "点一下")], pick: $oneTap) }
            line("听牌提示", "听牌后显示在等哪几张") { flip($showWaits, "听牌提示") }
            line("震动", "轮到你出牌时震一下") { flip($haptics, "震动") }
        case .view:
            line("坐下后的视角", "牌局里右上角也能换") { TileChoice(options: [(CameraMode.lookUp.rawValue, "抬头"), (CameraMode.seat.rawValue, "低头看牌"), (CameraMode.overhead.rawValue, "俯视"), (CameraMode.cinematic.rawValue, "侧位")], pick: $cameraMode) }
            line("画质", quality == 1 ? "边缘更干净，耗电多一点" : "边缘会有锯齿，更省电") { TileChoice(options: [(1, "精细"), (0, "省电")], pick: $quality) }
        case .about:
            VStack(alignment: .leading, spacing: 6) {
                Text("空壳麻将 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.system(size: 20, weight: .black))
                Text("空壳出品，绝对精品。").font(.system(size: 14))
            }
            note("禁止赌博", "本游戏不涉及赌博，仅供娱乐，禁止赌博。积分只记胜负，没有充值，不能兑换，也不能转让。请勿用本游戏的结果进行任何形式的赌博。")
            note("你的数据", "昵称、设置和战绩只存在这台手机上，不会上传。")
            note("人物模型", credits)
        }
    }

    private var credits: String {
        "王叔：“Indian Man in suit”，作者 Nodeaxis Interactive，CC BY 4.0（有改动：换算表情骨骼、调整西装颜色）。sketchfab.com/3d-models/indian-man-in-suit-985dd9756d89464b9380414b5b12d8aa\n\n"
        + (TableScene.hasBeard ? "阿强的头：“Man base mesh”，作者 BlakkMato，CC BY 4.0（有改动：只取头部，接到生成的身体上）。sketchfab.com/3d-models/man-base-mesh-a870a28384fb428da535b6a816fea73e\n\n" : "")
        + "本家的头：“Lolipop women”，李姐的头：“Japan Women in swimwear”，作者 YØD，CC BY 4.0（有改动：只取头部，去掉棒棒糖，接到生成的身体上）。sketchfab.com/3d-models/477a0017d9ee4a2792176ef45f2b73cc　sketchfab.com/3d-models/7c430952faaa4b09801b13f13fbd989f\n\n"
        + "授权全文：creativecommons.org/licenses/by/4.0\n\n其余身体和衣服由 MakeHuman / MPFB 生成，素材为 CC0。"
    }

    private func line<C: View>(_ t: String, _ sub: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.system(size: 16, weight: .heavy))
                Text(sub).font(.system(size: 12)).foregroundStyle(.white.opacity(0.78)).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            c().fixedSize()
        }
        .frame(minHeight: 44)
    }
    private func note(_ t: String, _ s: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.system(size: 15, weight: .heavy)).foregroundStyle(Paint.lamp)
            Text(s).font(.system(size: 13)).lineSpacing(3).foregroundStyle(.white.opacity(0.9)).textSelection(.enabled)
        }
    }
    /// 开关是一张会翻面的牌：开 = 红中面，关 = 扣着。
    private func flip(_ on: Binding<Bool>, _ name: String) -> some View {
        Button { withAnimation(.spring(duration: 0.3)) { on.wrappedValue.toggle() } } label: {
            Text(on.wrappedValue ? "开" : "关").font(.system(size: 16, weight: .black)).foregroundStyle(on.wrappedValue ? .white : Paint.ink.opacity(0.55)).frame(width: 56, height: 36)
        }
        .buttonStyle(TileButtonStyle(depth: 4, radius: 8, face: on.wrappedValue ? Paint.red : Color(red: 0.80, green: 0.80, blue: 0.76), edge: on.wrappedValue ? Color(red: 0.44, green: 0.04, blue: 0.10) : Color(red: 0.58, green: 0.57, blue: 0.53)))
        .accessibilityLabel(name).accessibilityValue(on.wrappedValue ? "开" : "关")
    }
    private func volume(_ t: String, _ sub: String, _ on: Binding<Bool>, _ v: Binding<Double>) -> some View {
        line(t, sub) {
            HStack(spacing: 14) {
                Slider(value: v, in: 0...1) { editing in if !editing { SoundEngine.shared.play(.clack) } }
                    .tint(Paint.lamp).frame(width: 190).disabled(!on.wrappedValue).opacity(on.wrappedValue ? 1 : 0.4).accessibilityLabel("\(t)音量")
                flip(on, t)
            }
        }
    }
}
