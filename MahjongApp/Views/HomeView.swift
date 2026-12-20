import SwiftUI
import RealityKit
import MahjongCore

/// 主页面：背景是实时渲染的棋牌室，四位牌友已经坐好，镜头慢慢绕桌。
struct HomeView: View {
    var onStart: () -> Void

    @State private var scene = TableScene()
    @State private var ready = false
    @State private var showSettings = false
    @State private var showRules = false

    private let gold = Color(red: 0.96, green: 0.78, blue: 0.42)

    var body: some View {
        ZStack {
            RealityView { content in
                scene.setup(content: &content)
            }
            .ignoresSafeArea()
            .task {
                SoundEngine.shared.start()
                await scene.buildRoom()
                scene.startShowcase()
                withAnimation(.easeOut(duration: 1.2)) { ready = true }
            }

            LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.35), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            HStack {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        Image("Logo").resizable().scaledToFit().frame(height: 62)
                            .shadow(color: .black.opacity(0.6), radius: 6, y: 3)
                        Text("空壳麻将")
                            .font(.system(size: 54, weight: .heavy, design: .serif))
                            .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.88, blue: 0.55), Color(red: 0.86, green: 0.55, blue: 0.2)],
                                                            startPoint: .top, endPoint: .bottom))
                            .shadow(color: .black.opacity(0.6), radius: 8, y: 4)
                    }
                    Text("一张桌子 · 四个人 · 一壶茶")
                        .font(.system(size: 16, weight: .medium, design: .serif))
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer().frame(height: 10)
                    menuButton("开始游戏", primary: true) { onStart() }
                    menuButton("玩法说明") { showRules = true }
                    menuButton("设置") { showSettings = true }
                    Spacer()
                    Text("v0.3 · 单机：你 + 3 位 AI 牌友")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.4))
                }
                .padding(.leading, 56)
                .padding(.vertical, 24)
                Spacer()
            }
            .opacity(ready ? 1 : 0)

            if !ready {
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().tint(gold)
                        Text("正在开门营业…").font(.system(size: 15, design: .serif)).foregroundStyle(.white.opacity(0.7))
                    }
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showRules) { RulesGuideView() }
        .onDisappear { scene.stopShowcase() }
    }

    func menuButton(_ title: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: {
            SoundEngine.shared.play(.button)
            action()
        }) {
            Text(title)
                .font(.system(size: 20, weight: .bold, design: .serif))
                .foregroundStyle(primary ? .black : .white)
                .frame(width: 220, height: 50)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(primary ? AnyShapeStyle(LinearGradient(colors: [Color(red: 1, green: 0.85, blue: 0.5), Color(red: 0.85, green: 0.55, blue: 0.2)],
                                                                    startPoint: .top, endPoint: .bottom))
                                      : AnyShapeStyle(Color.white.opacity(0.10)))
                )
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(primary ? 0 : 0.25), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct SettingsView: View {
    @AppStorage("sfxOn") private var sfxOn = true
    @AppStorage("voiceOn") private var voiceOn = true
    @AppStorage("ambientOn") private var ambientOn = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("声音") {
                    Toggle("牌声、骰子、洗牌机", isOn: $sfxOn)
                    Toggle("语音报牌（碰、杠、胡、牌名）", isOn: $voiceOn)
                    Toggle("棋牌室环境声", isOn: $ambientOn)
                }
                Section("说明") {
                    Text("广东、港式玩法自动用粤语报牌，台湾十六张用台湾腔国语。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("第三方素材") {
                    Text("王叔的人物模型：“Indian Man in suit”，作者 Nodeaxis Interactive，授权 CC Attribution 4.0（有改动：换算表情骨骼、调整西装颜色）。\nhttps://sketchfab.com/3d-models/indian-man-in-suit-985dd9756d89464b9380414b5b12d8aa\nhttps://creativecommons.org/licenses/by/4.0/")
                        .font(.footnote)
                    if TableScene.hasBeard {
                    Text("阿强的头部模型：“Man base mesh”，作者 BlakkMato，授权 CC Attribution 4.0（有改动：只取头部，接到生成的身体上）。\nhttps://sketchfab.com/3d-models/man-base-mesh-a870a28384fb428da535b6a816fea73e\nhttps://creativecommons.org/licenses/by/4.0/")
                        .font(.footnote)
                    }
                    Text("本家的头部模型：“Lolipop women”，李姐的头部模型：“Japan Women in swimwear”，作者均为 YØD，授权 CC Attribution 4.0（有改动：只取头部，去掉棒棒糖，接到生成的身体上）。\nhttps://sketchfab.com/3d-models/477a0017d9ee4a2792176ef45f2b73cc\nhttps://sketchfab.com/3d-models/7c430952faaa4b09801b13f13fbd989f\nhttps://creativecommons.org/licenses/by/4.0/")
                        .font(.footnote)
                    Text("阿强、本家、李姐的身体和衣服由 MakeHuman / MPFB 生成，素材为 CC0（公共领域）。")
                        .font(.footnote)
                }
            }
            .navigationTitle("设置")
            .toolbar { Button("完成") { dismiss() } }
        }
        .onChange(of: sfxOn) { SoundEngine.shared.applySettings() }
        .onChange(of: voiceOn) { SoundEngine.shared.applySettings() }
        .onChange(of: ambientOn) { SoundEngine.shared.applySettings() }
    }
}

struct RulesGuideView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List(RuleSet.allPresets, id: \.variant) { r in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(r.name).font(.headline)
                        Spacer()
                        Text(r.region).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(r.summary).font(.subheadline).foregroundStyle(.secondary)
                    Text(detail(r)).font(.footnote)
                }
                .padding(.vertical, 4)
            }
            .navigationTitle("玩法说明")
            .toolbar { Button("完成") { dismiss() } }
        }
    }

    func detail(_ r: RuleSet) -> String {
        var parts: [String] = ["\(r.tileSet.tileCount) 张", "手牌 \(r.handSize) 张"]
        parts.append(r.allowChi ? "可吃" : "不能吃")
        parts.append(r.allowDiscardWin ? "可点炮" : "只能自摸")
        if r.minFan > 0 { parts.append("\(r.minFan) 番起胡") }
        if r.fanCap > 0 { parts.append("\(r.fanCap) 番封顶") }
        if r.bloodBattle { parts.append("血战到底") }
        if r.supportsHorses {
            parts.append("可抓马（开局前设张数，默认\(r.horseText)）")
            parts.append(r.scoring == .hongzhong ? "马牌 1、5、9 和红中算中" : "马牌从庄家数起，数到赢家算中")
            parts.append("每中一马多收一份")
        }
        if r.wildcard != .none { parts.append("有癞子") }
        return parts.joined(separator: " · ")
    }
}
