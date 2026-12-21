import SwiftUI

/// 开场：四张牌拍在台呢上——空壳出品，再盖一枚“绝对精品”的印。后台同时在搭棋牌室。
struct SplashView: View {
    var ready: Bool
    var onLeave: () -> Void
    var onDone: () -> Void
    @State private var landed = 0
    @State private var stamped = false
    @State private var notice = false
    @State private var held = false
    @State private var leaving = false
    private let faces = ["kong", "ke", "chu", "pin"]
    private let tilt: [Double] = [-5, 2, -2, 4]

    var body: some View {
        ZStack {
            Felt().ignoresSafeArea()
            RadialGradient(colors: [.clear, .black.opacity(0.72)], center: .center, startRadius: 120, endRadius: 520).ignoresSafeArea()
            VStack(spacing: 26) {
                HStack(spacing: 14) {
                    ForEach(0..<4, id: \.self) { i in
                        face(i)
                            .rotation3DEffect(.degrees(landed > i ? 14 : 64), axis: (1, 0, 0), perspective: 0.6)
                            .rotationEffect(.degrees(tilt[i]))
                            .scaleEffect(landed > i ? 1 : 2.5)
                            .offset(y: landed > i ? CGFloat([2, -3, 4, 0][i]) : -300)
                            .opacity(landed > i ? 1 : 0)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    Word(name: "motto", height: 30, color: .white)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Paint.red))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.85), lineWidth: 1.5).padding(3))
                        .rotationEffect(.degrees(-7))
                        .scaleEffect(stamped ? 1 : 2.4)
                        .opacity(stamped ? 1 : 0)
                        .offset(x: 46, y: 26)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("空壳出品，绝对精品")
            }
            .offset(y: -18)
            VStack(spacing: 8) {
                Spacer()
                NoGambling(size: 15)
                Text(held && !ready ? "正在开门营业…" : " ").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            }
            .padding(.bottom, 18)
            .opacity(notice ? 1 : 0)
        }
        .opacity(leaving ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { if notice { held = true } }
        .onChange(of: ready) { leave() }
        .onChange(of: held) { leave() }
        .task {
            try? await Task.sleep(for: .seconds(0.35))
            for i in 0..<4 {
                withAnimation(.easeIn(duration: 0.17)) { landed = i + 1 }
                try? await Task.sleep(for: .seconds(0.16))
                SoundEngine.shared.play(.clack, volume: 1.1)
                try? await Task.sleep(for: .seconds(0.11))
            }
            withAnimation(.easeOut(duration: 0.4)) { notice = true }
            try? await Task.sleep(for: .seconds(0.25))
            withAnimation(.easeIn(duration: 0.14)) { stamped = true }
            try? await Task.sleep(for: .seconds(0.14))
            SoundEngine.shared.play(.pushDown, volume: 0.8)
            try? await Task.sleep(for: .seconds(1.9))
            held = true
        }
    }

    private func face(_ i: Int) -> some View {
        let img = TileFaceRenderer.url("t_title_" + faces[i], "jpg").flatMap { UIImage(contentsOfFile: $0.path) } ?? UIImage()
        return Image(uiImage: img).resizable().frame(width: 96, height: 128)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .modifier(TileShape(depth: 13, radius: 13))
    }

    private func leave() {
        guard ready, held, !leaving else { return }
        onLeave()
        withAnimation(.easeInOut(duration: 0.6)) { leaving = true }
        Task { try? await Task.sleep(for: .seconds(0.6)); onDone() }
    }
}
