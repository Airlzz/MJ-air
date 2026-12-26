import AVFoundation
import SwiftUI

/// 开场“上桌”：镜头贴着台呢掠过一排牌，一张“中”从天上拍下来，四周的牌震得一跳，镜头拉开，“上桌麻将”四个金字一个个落到桌上。
/// 画面是预先渲染好的短片（Tools/make_brand.py），由硬件解码，后台同时搭棋牌室也不会卡；这里管声音、震动、小字和收尾。
struct SplashView: View {
    var ready: Bool
    var onLeave: () -> Void
    var onDone: () -> Void
    @State private var film = Film()
    @State private var line = false
    @State private var push = false             // 等加载时镜头还在慢慢往前推
    @State private var held = false
    @State private var leaving = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            FilmView(player: film.player).ignoresSafeArea()
                .scaleEffect(leaving && !still ? 1.35 : push && !still ? 1.05 : 1, anchor: .init(x: 0.5, y: 0.5))
            GoldDust().ignoresSafeArea().opacity(line ? 1 : 0)
            GeometryReader { g in
                let h = g.size.height
                VStack(spacing: 5) {
                    Text("人齐了，上桌！").font(.system(size: h * 0.052, weight: .heavy)).tracking(h * 0.014)
                        .foregroundStyle(LinearGradient(colors: Hue.gold, startPoint: .top, endPoint: .bottom)).shadow(color: .black.opacity(0.6), radius: 5, y: 1)
                    Text(held && !ready ? "正在开门营业…" : "本游戏不涉及赌博，仅供娱乐，禁止赌博").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.82)).contentTransition(.opacity)
                }
                .offset(y: line ? 0 : 10).opacity(line ? 1 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, h * 0.035)
            }
            .ignoresSafeArea()
        }
        .opacity(leaving ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { if line { held = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("上桌麻将。人齐了，上桌！本游戏不涉及赌博，仅供娱乐，禁止赌博")
        .onChange(of: ready) { leave() }
        .onChange(of: held) { leave() }
        .task { await play() }
    }

    private func pause(_ t: Double) async { try? await Task.sleep(for: .seconds(t)) }
    /// 跟着片子的时间走，不自己数秒：手机忙的时候声音也不会跟画面错开。
    private func until(_ t: Double) async {
        let end = Date().addingTimeInterval(t + 2)
        while film.time < t, Date() < end, !Task.isCancelled { await pause(0.012) }
    }
    private func buzz(_ s: UIImpactFeedbackGenerator.FeedbackStyle) { if Pref.d.bool(forKey: "haptics") { UIImpactFeedbackGenerator(style: s).impactOccurred() } }
    private func play() async {
        if still { film.showEnd() } else {
            await film.start()
            await until(Film.slam)
            SoundEngine.shared.play(.pushDown, volume: 1.0); SoundEngine.shared.play(.clack, volume: 1.0); buzz(.heavy)
            for t in Film.letters {
                await until(t)
                SoundEngine.shared.play(.clack, volume: 0.75); buzz(.light)
            }
            await pause(0.25)
        }
        withAnimation(.easeOut(duration: 9)) { push = true }
        withAnimation(.easeOut(duration: 0.6)) { line = true }
        await pause(1.6)
        held = true
    }

    private func leave() {
        guard ready, held, !leaving else { return }
        onLeave()
        withAnimation(.easeInOut(duration: 0.8)) { leaving = true }
        Task { await pause(0.8); onDone() }
    }
}

/// 开场短片。没有声轨，不会打断用户正在放的音乐。
@MainActor
final class Film {
    /// 片子里的时刻（秒），跟 Tools/make_brand.py 里的 HIT、t0 对着：牌拍下来、四个字落地。
    static let slam = 1.92, letters = [2.58, 2.71, 2.84, 2.97]
    let player: AVPlayer
    var time: Double { player.currentTime().seconds }
    init() {
        let u = Bundle.main.url(forResource: "opening", withExtension: "mp4") ?? Bundle.main.url(forResource: "opening", withExtension: "mp4", subdirectory: "UI")
        player = AVPlayer(playerItem: u.map { AVPlayerItem(url: $0) })
        player.isMuted = true
        player.actionAtItemEnd = .pause          // 停在最后一帧
        player.preventsDisplaySleepDuringVideoPlayback = false
    }
    /// 等第一帧备好再放，字幕和声音才对得上；备不好最多等一秒，不挡着进游戏。
    func start() async {
        for _ in 0..<50 where player.currentItem?.status != .readyToPlay { try? await Task.sleep(for: .seconds(0.02)) }
        player.play()
    }
    func showEnd() { player.seek(to: CMTime(value: 396, timescale: 100), toleranceBefore: .zero, toleranceAfter: .positiveInfinity) }
}
private struct FilmView: UIViewRepresentable {
    let player: AVPlayer
    final class Layer: UIView { override class var layerClass: AnyClass { AVPlayerLayer.self } }
    func makeUIView(context: Context) -> Layer {
        let v = Layer(), l = v.layer as! AVPlayerLayer
        l.player = player; l.videoGravity = .resizeAspectFill
        v.isUserInteractionEnabled = false
        return v
    }
    func updateUIView(_ v: Layer, context: Context) {}
}

/// 开场结束后只有房间、人和一个按钮。点屏幕哪里都行，点了功能才浮出来。
struct StartGate: View {
    var onTap: () -> Void
    @State private var shown = false
    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .bottom) {
                GoldDust()
                Text("点一下，上桌").font(.system(size: 23, weight: .black)).tracking(4).foregroundStyle(Hue.goldInk)
                    .padding(.horizontal, 38).frame(height: 56).background(GameCard(colors: Hue.gold, radius: 28, sweep: true))
                    .modifier(Breath()).scaleEffect(shown ? 1 : 0.7).opacity(shown ? 1 : 0).padding(.bottom, 26)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .ignoresSafeArea()
        .task {
            try? await Task.sleep(for: .seconds(0.7))
            withAnimation(.spring(duration: 0.55, bounce: 0.4)) { shown = true }
        }
    }
}
