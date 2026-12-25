import SwiftUI
import RealityKit
import Metal
import QuartzCore

/// 画面档位。分辨率按“长边多少像素”算，跟手机型号无关；帧率是上限，屏幕不支持就按屏幕来。
struct Graphics: Equatable {
    /// 长边像素：0 = 跟屏幕一样；-1 = 自动，1920 左右，肉眼几乎分不出，耗电少四成。
    var width: Int
    var fps: Int

    static let widths: [(Int, String)] = [(-1, "自动"), (1280, "720P"), (1920, "1080P"), (0, "原生"), (3840, "4K")]
    static let rates: [(Int, String)] = [(30, "30"), (60, "60"), (120, "120")]
    static var maxRate: Int { UIScreen.main.maximumFramesPerSecond }

    /// 每个点画几个像素。
    func scale(for size: CGSize) -> CGFloat {
        let screen = UIScreen.main.scale, long = max(size.width, size.height, 1)
        if width < 0 { return min(screen, max(1.75, min(2.05, 1920 / long))) }
        return width == 0 ? screen : min(4.6, max(0.8, CGFloat(width) / long))
    }
}

/// 3D 画面。自己掌握渲染循环：画多大、一秒画几张、什么时候停，都由这里说了算。
/// （ARView 的帧率开关实测压不住，选 30 照样跑满，白白发热。）
struct Stage: UIViewRepresentable {
    let scene: TableScene
    var graphics: Graphics
    /// 主页、看设置时不需要满帧。
    var calm: Bool

    func makeUIView(context: Context) -> StageView {
        let v = StageView(frame: .zero)
        scene.view = v
        scene.attach(to: v)
        v.onResize = { [weak scene] in scene?.refit() }
        return v
    }
    func updateUIView(_ v: StageView, context: Context) {
        v.graphics = graphics
        v.calm = calm
        v.apply()
    }
    static func dismantleUIView(_ v: StageView, coordinator: ()) { v.stop() }
}

final class StageView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metal: CAMetalLayer { layer as! CAMetalLayer }

    var graphics = Graphics(width: -1, fps: 60)
    var calm = false
    /// 发热时系统要求降档。
    var throttle: CGFloat = 1
    /// 屏幕尺寸变了（转屏、折叠屏开合、iPad 拉窗口）：镜头要重新摆。
    var onResize: (() -> Void)?
    /// 桌上有没有东西在动。轮到你想牌、别的都停着时降一半帧率，牌一动、手一碰马上升回来。
    var lively: (() -> Bool)?
    private var awake: CFTimeInterval = 0
    func wake() { awake = CACurrentMediaTime() + 1.5 }
    /// 每一帧画之前。
    var onFrame: ((TimeInterval) -> Void)?

    private let clock = GPUClock()
    /// 调试：上次问到现在，显卡平均每帧忙多久（毫秒）。
    func gpuTime() -> Double { clock.take() }

    #if targetEnvironment(simulator)
    /// 调试：MJ_TALLY=文件，随时能查画了多少帧。
    private var drawn = 0
    private static let tally = ProcessInfo.processInfo.environment["MJ_TALLY"]
    #endif
    private let renderer: RealityRenderer?
    private var link: CADisplayLink?
    private var before: CFTimeInterval = 0
    private var pending = 0
    private var last = CGSize.zero
    private var watchers: [any NSObjectProtocol] = []
    private var camera: Entity?

    override init(frame: CGRect) {
        renderer = try? RealityRenderer()
        super.init(frame: frame)
        isOpaque = true
        backgroundColor = .black
        metal.device = MTLCreateSystemDefaultDevice()
        metal.pixelFormat = .bgra8Unorm_srgb
        metal.colorspace = CGColorSpace(name: CGColorSpace.displayP3)          // RealityKit 输出的就是广色域
        metal.maximumDrawableCount = 3
        metal.allowsNextDrawableTimeout = true
        metal.isOpaque = true
        renderer?.cameraSettings.colorBackground = .color(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        renderer?.cameraSettings.antialiasing = .multisample4X
        renderer?.cameraSettings.isToneMappingEnabled = true
        let n = NotificationCenter.default
        watchers = [
            n.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.link?.isPaused = true } },
            n.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.before = 0; self?.link?.isPaused = false } },
        ]
    }
    required init?(coder: NSCoder) { fatalError("不从故事板创建") }

    func show(_ root: Entity, camera: Entity) {
        renderer?.entities.append(root)
        renderer?.activeCamera = camera
        self.camera = camera
    }
    func stop() {
        link?.invalidate(); link = nil
        for w in watchers { NotificationCenter.default.removeObserver(w) }
        watchers = []
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { link?.invalidate(); link = nil; return }
        guard link == nil else { return }
        before = 0
        let l = CADisplayLink(target: Beat(self), selector: #selector(Beat.tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        apply()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        apply()
        if last != .zero, last != bounds.size { onResize?() }
        last = bounds.size
    }

    func apply() {
        guard bounds.width > 1 else { return }
        let s = graphics.scale(for: bounds.size) * throttle
        let size = CGSize(width: (bounds.width * s).rounded(), height: (bounds.height * s).rounded())
        if metal.drawableSize != size { metal.drawableSize = size }
        var want = min(graphics.fps, Graphics.maxRate)
        if calm || throttle < 0.8 { want = min(60, want) }
        let now = CACurrentMediaTime()
        if lively?() ?? true { awake = max(awake, now + 0.5) }
        if now > awake { want = Graphics.maxRate >= 120 ? min(40, want) : min(30, want) }
        let r = CAFrameRateRange(minimum: Float(want), maximum: Float(want), preferred: Float(want))
        if link?.preferredFrameRateRange != r { link?.preferredFrameRateRange = r }
    }
    var pixels: CGSize { metal.drawableSize }

    /// 显卡还欠着两帧就跳过这一拍，不在主线程上干等，触摸不会被拖慢。
    fileprivate func beat(_ now: CFTimeInterval) {
        guard let renderer, bounds.width > 1, pending < 2 else { return }
        apply()
        let dt = before == 0 ? 1.0 / 60 : min(0.25, now - before)
        guard let d = metal.nextDrawable() else { return }
        before = now
        onFrame?(dt)
        #if targetEnvironment(simulator)
        drawn += 1; if drawn % 10 == 0, let f = Self.tally { try? "\(drawn)".write(toFile: f, atomically: true, encoding: .utf8) }
        #endif
        guard let out = try? RealityRenderer.CameraOutput(.singleProjection(colorTexture: d.texture)) else { return }
        pending += 1
        nonisolated(unsafe) let page = d
        let clock = clock
        do {
            try renderer.updateAndRender(deltaTime: dt, cameraOutput: out, whenScheduled: { _ in clock.start(); page.present() }, onComplete: { [weak self] _ in
                clock.stop()
                Task { @MainActor in self?.pending -= 1 }
            })
        } catch { pending -= 1 }
    }
    #if targetEnvironment(simulator)
    func msaa(_ on: Bool) { renderer?.cameraSettings.antialiasing = on ? .multisample4X : .none }
    #endif

    /// 屏幕上一点（整窗坐标）射进场景的方向。
    func ray(at point: CGPoint) -> (origin: SIMD3<Float>, direction: SIMD3<Float>)? {
        guard let camera, let c = camera.components[PerspectiveCameraComponent.self], bounds.height > 1 else { return nil }
        let p = convert(point, from: nil)
        let h = tan(c.fieldOfViewInDegrees * .pi / 360), w = h * Float(bounds.width / bounds.height)
        let v = SIMD3<Float>((Float(p.x / bounds.width) * 2 - 1) * w, (1 - Float(p.y / bounds.height) * 2) * h, -1)
        return (camera.position(relativeTo: nil), simd_normalize(camera.orientation(relativeTo: nil).act(v)))
    }
}

/// 不让刷新时钟抓住画面不放。
private final class Beat: NSObject {
    weak var view: StageView?
    init(_ v: StageView) { view = v }
    @MainActor @objc func tick(_ l: CADisplayLink) {
        if let view { view.beat(l.timestamp) } else { l.invalidate() }
    }
}

/// 显卡一帧画多久：从交上去到画完。
private final class GPUClock: @unchecked Sendable {
    private let lock = NSLock()
    private var began = 0.0, sum = 0.0, n = 0.0
    func start() { lock.withLock { began = CACurrentMediaTime() } }
    func stop() { lock.withLock { sum += CACurrentMediaTime() - began; n += 1 } }
    func take() -> Double { lock.withLock { defer { sum = 0; n = 0 }; return n > 0 ? sum / n * 1000 : 0 } }
}
