import simd

/// 左右一对：0 = 左，1 = 右。不用数组，每帧都要算，省得反复申请内存。
struct Pair<T> {
    var left: T, right: T
    init(_ l: T, _ r: T) { (left, right) = (l, r) }
    subscript(i: Int) -> T {
        get { i == 0 ? left : right }
        set { if i == 0 { left = newValue } else { right = newValue } }
    }
    func map<U>(_ f: (T) -> U) -> Pair<U> { Pair<U>(f(left), f(right)) }
}

/// 离开座位以后的身体姿势。脚用世界坐标钉在地上，腿由 RealCharacter 反算，所以走路不会打滑。
struct BodyPose {
    /// 髋部正下方的地面点。
    var ground = SIMD3<Float>()
    /// 朝向，0 = 面朝 -z。
    var yaw: Float = 0
    /// 骨盆离地多高。
    var hip: Float = 0.55
    /// 骨盆左右晃、倾斜、扭转。
    var sway: Float = 0, roll: Float = 0, turn: Float = 0
    /// 上身前倾、胸口反向扭转。
    var lean: Float = 0.05, chest: Float = 0
    var ankle = Pair(SIMD3<Float>(), SIMD3<Float>())
    var footYaw = Pair<Float>(0, 0)
    /// 正 = 脚跟抬起，负 = 脚尖翘起。
    var footPitch = Pair<Float>(0, 0)
    /// 手臂垂着的程度（1 = 走路时自然下垂，0 = 手去够目标点），以及摆臂角度（正 = 往前）。
    var hang = Pair<Float>(0, 0), swing = Pair<Float>(0, 0)
    /// 动作来自真人捕捉：身体、腿、手臂照着演，lean 只是额外再弯多少，脚踝用上面的 ankle 校正。
    var mocap = false

    static func forward(_ yaw: Float) -> SIMD3<Float> { [-sin(yaw), 0, -cos(yaw)] }
    static func right(_ yaw: Float) -> SIMD3<Float> { [cos(yaw), 0, -sin(yaw)] }
}

/// 身材：站着时骨盆多高、脚踝多高。装模型时量出来。
struct Build { var stand: Float = 0.93, ankle: Float = 0.075 }

@inline(__always) func ease(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}
/// 两个角之间最短的转法。
func turned(_ a: Float, _ b: Float, _ k: Float) -> Float {
    var d = (b - a).truncatingRemainder(dividingBy: 2 * .pi)
    if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
    return a + d * k
}

/// 走路的路线：折线把拐角磨圆。
struct Route {
    private(set) var points: [SIMD3<Float>]
    private var lengths: [Float] = [0]
    var length: Float { lengths.last ?? 0 }

    init(_ corners: [SIMD3<Float>]) {
        var p = corners
        for _ in 0..<4 where p.count > 2 {
            var q = [p[0]]
            for i in 0..<(p.count - 1) {
                if i > 0 { q.append(simd_mix(p[i], p[i + 1], SIMD3(repeating: 0.25))) }
                if i < p.count - 2 { q.append(simd_mix(p[i], p[i + 1], SIMD3(repeating: 0.75))) }
            }
            q.append(p[p.count - 1])
            p = q
        }
        points = p
        for i in 1..<max(1, p.count) { lengths.append(lengths[i - 1] + simd_length(p[i] - p[i - 1])) }
    }
    func at(_ s: Float) -> SIMD3<Float> {
        guard points.count > 1, s > 0 else { return points[0] }
        guard s < length, let i = lengths.firstIndex(where: { $0 >= s }), i > 0 else { return points[points.count - 1] }
        return simd_mix(points[i - 1], points[i], SIMD3(repeating: (s - lengths[i - 1]) / max(1e-5, lengths[i] - lengths[i - 1])))
    }
    /// 往哪走：前后各看一点，拐弯时身子提前转。
    func yaw(_ s: Float) -> Float {
        let d = at(min(length, s + 0.30)) - at(max(0, s - 0.12))
        return simd_length(d) > 1e-4 ? atan2(-d.x, -d.z) : 0
    }
}

/// 每个人走路的样子。
struct Stride {
    var speed: Float = 1.12          // 米/秒
    var step: Float = 0.53           // 一步多少秒
    var arms: Float = 0.42           // 摆臂幅度
    var width: Float = 0.085         // 两脚离中线多远
    var bob: Float = 1               // 身子晃的程度
    var lean: Float = 0.05
    static let all: [Stride] = [
        Stride(speed: 1.10, step: 0.50, arms: 0.36, width: 0.060, bob: 1.15),                // 我：步子小，轻快
        Stride(speed: 1.00, step: 0.59, arms: 0.30, width: 0.095, bob: 0.8, lean: 0.03),     // 王叔：慢悠悠
        Stride(speed: 1.12, step: 0.51, arms: 0.44, width: 0.060, bob: 1.2),                 // 李姐
        Stride(speed: 1.28, step: 0.50, arms: 0.52, width: 0.105, bob: 1.1, lean: 0.08),     // 阿强：大步流星
    ]
}

/// 沿路线走一趟。每帧推进一次，给出姿势；`done` 表示人站定、两脚都踩稳了。
struct Walk {
    let route: Route
    let style: Stride
    let build: Build
    private let from: Float, to: Float
    private let up: Float = 0.75, down: Float = 0.85         // 起步、收步各用多久
    private let total: Float
    private let headings: [Float]
    private var t: Float = 0
    // 两只脚
    private var foot: Pair<SIMD3<Float>>, yaw: Pair<Float>, old: Pair<SIMD3<Float>>, oldYaw: Pair<Float>, goal: Pair<SIMD3<Float>>, goalYaw: Pair<Float>
    private var landed = Pair<Float>(-9, -9)        // 上次落地的时间
    private var power = Pair<Float>(0, 0)           // 这一步迈多大（0…1），决定脚跟脚尖抬多高
    private var active = 1, begun: Float = 0, moving = false
    private(set) var done = false
    /// 刚落地的那一帧为真，用来放脚步声。
    private(set) var tapped = false

    init(route: Route, from: Float, to: Float, feet: Pair<SIMD3<Float>>, feetYaw: Pair<Float>, style: Stride, build: Build) {
        (self.route, self.from, self.to, self.style, self.build) = (route, from, to, style, build)
        (foot, old, goal) = (feet, feet, feet)
        (yaw, oldYaw, goalYaw) = (feetYaw, feetYaw, feetYaw)
        // 路上每 5 厘米的朝向，一路累加不跳圈，免得跨过 180° 时整个人瞬间拧过去
        var y = from, list: [Float] = []
        for i in 0...max(1, Int(route.length / 0.05)) { y = turned(y, route.yaw(Float(i) * 0.05), 1); list.append(y) }
        headings = list
        // 路太短就走慢点
        total = max(route.length / style.speed + (up + down) / 2, up + down)
        // 先迈离目标近的那只脚
        let d = route.at(min(0.5, route.length)) - route.at(0)
        active = simd_dot(d, BodyPose.right(from)) > 0 ? 1 : 0
        begun = 0
    }

    private var peak: Float { route.length / max(0.1, total - (up + down) / 2) }
    /// 到时刻 x 一共走了多远（匀加速、匀速、匀减速，两头磨圆）。
    private func distance(_ x: Float) -> Float {
        func ramp(_ u: Float) -> Float { let c = min(1, max(0, u)); return c * c * c - c * c * c * c / 2 }        // ∫ smoothstep
        let a = up * ramp(x / up) * peak, b = max(0, min(x, total - down) - up) * peak
        let c = down * (0.5 - ramp((total - x) / down)) * peak
        return a + b + (x > total - down ? c : 0)
    }
    private func body(_ x: Float) -> (SIMD3<Float>, Float) {
        let s = distance(min(x, total)), p = route.at(s)
        let k = min(Float(headings.count - 1), s / 0.05), i = Int(k), next = min(i + 1, headings.count - 1)
        let along = headings[i] + (headings[next] - headings[i]) * (k - Float(i))
        var y = from + (along - from) * ease(0, 0.85, x)
        y += (turned(headings[headings.count - 1], to, 1) - y) * ease(total - 1.15, total - 0.05, x)
        return (p, y)
    }
    private func footing(_ f: Int, _ x: Float) -> (SIMD3<Float>, Float) {
        let (p, y) = body(x), side: Float = f == 0 ? -1 : 1
        return (p + BodyPose.right(y) * side * style.width, y - side * 0.10)
    }

    mutating func advance(_ dt: Float) -> BodyPose {
        t += dt
        tapped = false
        let T = style.step, air = T * 0.80
        if !moving || t - begun >= T {                                        // 该迈下一步了
            if moving { active = 1 - active }
            let mid = t + T * 1.38                                            // 脚落在“身子经过它上方”的那个点
            let g = footing(active, mid), other = footing(1 - active, mid)
            func off(_ f: Int, _ g: (SIMD3<Float>, Float)) -> Bool { simd_length(g.0 - foot[f]) > 0.035 || abs(turned(yaw[f], g.1, 1) - yaw[f]) > 0.12 }
            if off(active, g) || t < total - 0.2 {
                moving = true
            } else if off(1 - active, other) { active = 1 - active; moving = true } else { moving = false; if t > total { done = true } }
            if moving {
                begun = t
                old[active] = foot[active]; oldYaw[active] = yaw[active]
                (goal[active], goalYaw[active]) = footing(active, mid)
                power[active] = min(1.15, simd_length(goal[active] - old[active]) / 1.05)
            }
        }
        let u = moving ? min(1, (t - begun) / T) : 0
        let (p, y) = body(t)
        var out = BodyPose(ground: p, yaw: y, hip: build.stand, lean: style.lean)
        let k = moving ? power[active] : 0, sgn: Float = active == 0 ? -1 : 1      // 迈右脚时 +1

        for f in 0..<2 {
            var pitch: Float = 0, lift: Float = 0
            if moving, f == active {
                let w = min(1, (t - begun) / air)
                let e = w * w * (3 - 2 * w) * 0.72 + w * 0.28                 // 摆动中段最快
                foot[f] = simd_mix(old[f], goal[f], SIMD3(repeating: e))
                yaw[f] = turned(oldYaw[f], goalYaw[f], ease(0.1, 0.9, w))
                lift = sin(.pi * min(1, w * 1.05)) * (0.022 + 0.030 * k)
                pitch = w < 0.22 ? 0.62 * k + 0.16 * k * ease(0, 0.22, w) : 0.78 * k * (1 - ease(0.22, 0.62, w)) - 0.30 * k * ease(0.55, 0.92, w)
                if w >= 1, landed[f] < begun { landed[f] = t; foot[f] = goal[f]; yaw[f] = goalYaw[f]; tapped = true }
                if w >= 1 { pitch = -0.30 * k * (1 - ease(0, 0.12, t - landed[f])) }
            } else {
                pitch = -0.30 * power[f] * (1 - ease(0, 0.12, t - landed[f]))                       // 脚跟先着地，脚掌再拍下来
                if moving, t < total + T { pitch += 0.62 * k * ease(0.58, 1.0, u) * (landed[f] > -1 ? 1 : 0.5) * (t + (T - (t - begun)) < total + 0.3 ? 1 : 0) }   // 快离地时脚跟先起来
            }
            out.footYaw[f] = yaw[f]; out.footPitch[f] = pitch
            out.ankle[f] = Self.ankle(at: foot[f], yaw: yaw[f], pitch: pitch, lift: lift, height: build.ankle)
        }
        let pulse = sin(.pi * u) * k, c = cos(.pi * u) * k
        out.sway = -sgn * 0.024 * pulse * style.bob                           // 重心移到支撑脚
        out.roll = -sgn * 0.045 * pulse * style.bob                            // 迈腿那侧的胯低一点
        out.turn = -sgn * 0.09 * c * style.bob
        out.chest = -out.turn * 1.7
        out.swing[active] = style.arms * c
        out.swing[1 - active] = -style.arms * c
        out.hang = Pair(1, 1)
        return out
    }

    /// 脚掌贴地转动：抬脚跟绕前脚掌转，翘脚尖绕脚跟转。
    static func ankle(at p: SIMD3<Float>, yaw: Float, pitch: Float, lift: Float, height h: Float) -> SIMD3<Float> {
        let pivot: Float = pitch > 0 ? -0.125 : 0.055                          // 脚的局部坐标：前 = -z
        let a = simd_quatf(angle: -pitch, axis: [1, 0, 0]).act([0, h, -pivot]) + SIMD3<Float>(0, lift, pivot)
        return p + simd_quatf(angle: yaw, axis: [0, 1, 0]).act(a)
    }
}

/// 坐下、站起、挪椅子之间的过渡：脚不动，髋部走弧线，上身先往前探再立起来。
struct Settle {
    let from: BodyPose, to: BodyPose
    let duration: Float
    /// 坐下 = true；站起 = false。
    let sitting: Bool
    private(set) var t: Float = 0
    var done: Bool { t >= duration }

    init(from: BodyPose, to: BodyPose, sitting: Bool, duration: Float) { (self.from, self.to, self.sitting, self.duration) = (from, to, sitting, duration) }

    mutating func advance(_ dt: Float) -> BodyPose {
        t = min(duration, t + dt)
        let x = t / duration
        // 站起：先探身，再把重心送到脚上，最后伸直；坐下反过来
        let go = sitting ? ease(0.02, 0.80, x) : ease(0.10, 0.80, x), rise = sitting ? ease(0.10, 0.92, x) : ease(0.26, 0.98, x)
        var p = to
        p.ground = simd_mix(from.ground, to.ground, SIMD3(repeating: go))
        p.yaw = turned(from.yaw, to.yaw, ease(0, 1, x))
        p.hip = from.hip + (to.hip - from.hip) * rise
        let bow = sitting ? ease(0, 0.45, x) * (1 - ease(0.62, 1, x)) : ease(0, 0.32, x) * (1 - ease(0.45, 0.95, x))
        p.lean = from.lean + (to.lean - from.lean) * x + 0.58 * bow
        for f in 0..<2 {
            // 脚要挪的话，两只先后小步挪
            let w = ease(f == 0 ? 0 : 0.12, f == 0 ? 0.30 : 0.42, x)
            p.ankle[f] = simd_mix(from.ankle[f], to.ankle[f], SIMD3(repeating: w))
            p.ankle[f].y += sin(.pi * w) * min(0.03, simd_length(to.ankle[f] - from.ankle[f]) * 0.2)
            p.footYaw[f] = turned(from.footYaw[f], to.footYaw[f], w)
            p.footPitch[f] = from.footPitch[f] * (1 - w) + to.footPitch[f] * w
            p.hang[f] = from.hang[f] + (to.hang[f] - from.hang[f]) * (sitting ? ease(0.35, 0.95, x) : ease(0.45, 1, x))
            p.swing[f] = from.swing[f] * (1 - ease(0, 0.3, x)) + 0.20 * bow
        }
        p.sway = from.sway * (1 - x); p.roll = 0; p.turn = 0; p.chest = 0
        return p
    }
}

/// 踩住的脚钉在地上不动；抬起来以后，把钉住时积下的偏差慢慢消掉。
struct FootLock {
    private(set) var locked = false
    var travelled: Float = 0
    private var at = SIMD3<Float>(), yaw: Float = 0, err = SIMD3<Float>(), errYaw: Float = 0, out: SIMD3<Float>?, outYaw: Float = 0

    mutating func solve(_ goal: SIMD3<Float>, _ goalYaw: Float, planted: Bool, _ dt: Float) -> (SIMD3<Float>, Float) {
        guard let last = out else { out = goal; outYaw = goalYaw; at = goal; yaw = goalYaw; locked = planted; return (goal, goalYaw) }
        func flat(_ v: SIMD3<Float>) -> SIMD3<Float> { SIMD3(v.x, 0, v.z) }
        if locked {
            let far = simd_length(flat(goal - at)), twist = abs(turned(yaw, goalYaw, 1) - yaw)
            if !planted || far > 0.20 || twist > 0.75 { locked = false; err = flat(at - goal); errYaw = turned(goalYaw, yaw, 1) - goalYaw }
        } else if planted, simd_length(err) < 0.03, abs(errYaw) < 0.25 { locked = true; at = last; yaw = outYaw }
        var p: SIMD3<Float>, y: Float
        if locked { p = SIMD3(at.x, goal.y, at.z); y = yaw } else {
            let k = exp(-dt * 13); err *= k; errYaw *= k
            p = goal + err; y = goalYaw + errYaw
            // 该踩着却在挪（原地转身）：小抬一下脚，别蹭着地滑
            if planted { p.y += min(0.03, simd_length(err) * 0.35) }
        }
        travelled += simd_length(flat(p - last))
        out = p; outYaw = y
        return (p, y)
    }
}
