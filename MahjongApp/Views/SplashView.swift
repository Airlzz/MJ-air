import SwiftUI

/// 开场：三张牌笑眯眯地落下来——“坐下之前是朋友”，下一秒一起变脸，亮出名字。后台同时在搭棋牌室。
struct SplashView: View {
    var ready: Bool
    var onLeave: () -> Void
    var onDone: () -> Void
    @State private var landed = 0
    @State private var squash = [false, false, false]
    @State private var foe = false              // 变脸了
    @State private var shake: CGFloat = 0
    @State private var line = false
    @State private var held = false
    @State private var leaving = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            ZStack {
                Flat.felt
                RadialGradient(colors: [.white.opacity(0.20), .clear], center: .init(x: 0.5, y: 0.36), startRadius: 10, endRadius: 520)
                RadialGradient(colors: [.clear, Flat.night], center: .init(x: 0.5, y: 0.42), startRadius: 130, endRadius: 620).opacity(foe ? 1 : 0)
            }
            .ignoresSafeArea()
            .opacity(leaving ? 0 : 1)

            FitScale {
                ZStack {
                    VStack(spacing: 0) {
                        HStack(alignment: .bottom, spacing: foe ? 2 : 20) { ForEach(0..<3, id: \.self) { card($0) } }
                            .frame(height: 210)
                            .offset(x: shake)
                        ZStack {
                            Text("坐下之前是朋友").font(.system(size: 24, weight: .bold)).tracking(5)
                                .opacity(line && !foe ? 1 : 0).offset(y: line ? 0 : 10)
                            Word(name: "name", height: 62, color: .white)
                                .scaleEffect(foe ? 1 : 2.6).opacity(foe ? 1 : 0)
                        }
                        .frame(height: 92)
                    }
                    .foregroundStyle(.white)
                    .scaleEffect(leaving && !still ? 1.5 : 1).blur(radius: leaving && !still ? 14 : 0)
                    .offset(y: -14)
                    VStack(spacing: 5) {
                        Spacer()
                        if held && !ready { Text("正在开门营业…").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.75)) }
                        NoGambling(size: 13)
                    }
                    .padding(.bottom, 14).opacity(landed > 0 ? 1 : 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .opacity(leaving ? 0 : 1)
        }
        .contentShape(Rectangle())
        .onTapGesture { if foe { held = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("三个敌人。坐下之前是朋友。本游戏不涉及赌博，仅供娱乐，禁止赌博")
        .onChange(of: ready) { leave() }
        .onChange(of: held) { leave() }
        .task { await play() }
    }

    private func card(_ i: Int) -> some View {
        let down = landed > i, mid = i == 1
        return ZStack {
            FoeFace(index: i, foe: false).opacity(foe ? 0 : 1)
            FoeFace(index: i, foe: true).opacity(foe ? 1 : 0)
        }
        .frame(width: 142, height: 189)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 12)
        .scaleEffect(x: squash[i] ? 1.08 : 1, y: squash[i] ? 0.88 : 1, anchor: .bottom)
        .rotationEffect(.degrees(down ? (foe ? [-9, 0, 9][i] : [-3, 1.5, 4][i]) : [-26, 14, 30][i]), anchor: .bottom)
        .scaleEffect(foe ? (mid ? 1.14 : 0.96) : 1, anchor: .bottom)
        .offset(y: down ? 0 : -430)
        .zIndex(mid ? 1 : 0)
    }

    private func pause(_ t: Double) async { try? await Task.sleep(for: .seconds(t)) }
    private func play() async {
        for i in 0..<3 { _ = FoeFace.image(i, true); _ = FoeFace.image(i, false) }
        await pause(0.30)
        for i in 0..<3 {
            withAnimation(.easeIn(duration: 0.22)) { landed = i + 1 }
            await pause(0.21)
            SoundEngine.shared.play(.clack, volume: 1.0)
            withAnimation(.easeOut(duration: 0.06)) { squash[i] = true }
            await pause(0.07)
            withAnimation(.spring(duration: 0.38, bounce: 0.55)) { squash[i] = false }
            await pause(0.07)
        }
        withAnimation(.easeOut(duration: 0.35)) { line = true }
        await pause(1.05)
        // 变脸：先一起往下一蹲，再弹起来
        withAnimation(.easeOut(duration: 0.10)) { squash = [true, true, true] }
        await pause(0.11)
        SoundEngine.shared.play(.pushDown, volume: 1.0)
        withAnimation(.spring(duration: 0.32, bounce: 0.42)) { foe = true; squash = [false, false, false] }
        if !still { for k in 0..<6 { withAnimation(.linear(duration: 0.035)) { shake = k % 2 == 0 ? 7 - CGFloat(k) : CGFloat(k) - 7 }; await pause(0.035) }; withAnimation(.linear(duration: 0.04)) { shake = 0 } }
        await pause(1.45)
        held = true
    }

    private func leave() {
        guard ready, held, !leaving else { return }
        onLeave()
        withAnimation(.easeInOut(duration: 0.85)) { leaving = true }
        Task { await pause(0.85); onDone() }
    }
}

/// 开场结束后先什么都不放，只有房间和人。点一下屏幕，功能才浮出来。
struct StartGate: View {
    var onTap: () -> Void
    @State private var shown = false
    @State private var glow = false
    var body: some View {
        Button(action: onTap) {
            Text("点击屏幕开始").font(.system(size: 20, weight: .bold)).tracking(7).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.65), radius: 7, y: 1)
                .opacity(glow ? 1 : 0.42)
                .opacity(shown ? 1 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .ignoresSafeArea()
        .task {
            try? await Task.sleep(for: .seconds(1.3))
            withAnimation(.easeOut(duration: 0.8)) { shown = true }
            withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: true)) { glow = true }
        }
    }
}
