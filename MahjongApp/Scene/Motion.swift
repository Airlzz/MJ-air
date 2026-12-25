import Foundation
import QuartzCore
import simd

/// 真人动作捕捉（Microsoft Rocketbox，MIT）。由 Tools/bake_motion.py、pack_motion.py 做成 motion.bin。
/// 每根骨头存的是“相对参考站姿转了多少”，所以能套到任何一位人物身上。
final class MotionLibrary: @unchecked Sendable {
    struct Clip {
        let name: String
        let n: Int
        fileprivate let at: Int, q: Int
        var seconds: Float { Float(n - 1) / 30 }
    }
    struct Reference { let dirs: [SIMD3<Float>]; let leg: Float, ankle: Float }

    static let shared: MotionLibrary? = MotionLibrary()
    let bones: [String]
    let clips: [String: Clip]
    let man: Reference, woman: Reference
    private let data: Data
    private let base: Int

    private struct Head: Decodable {
        struct R: Decodable { let dirs: [[Float]]; let leg, ankle: Float }
        struct C: Decodable { let at, n, q: Int }
        let bones: [String], m, f: R, clips: [String: C]
    }
    private init?() {
        guard let u = Persona.url("motion", "bin"), let d = try? Data(contentsOf: u, options: .mappedIfSafe), d.count > 8 else { return nil }
        let len = Int(d.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        guard let h = try? JSONDecoder().decode(Head.self, from: d.subdata(in: 4..<(4 + len))) else { return nil }
        data = d; base = 4 + len; bones = h.bones
        func ref(_ r: Head.R) -> Reference { Reference(dirs: r.dirs.map { SIMD3($0[0], $0[1], $0[2]) }, leg: r.leg, ankle: r.ankle) }
        man = ref(h.m); woman = ref(h.f)
        clips = Dictionary(uniqueKeysWithValues: h.clips.map { ($0.key, Clip(name: $0.key, n: $0.value.n, at: $0.value.at, q: $0.value.q)) })
    }
    func clip(_ name: String, woman: Bool) -> Clip? { clips[(woman ? "f_" : "m_") + name] }

    /// 取某一刻的姿势，两帧之间插值。
    func sample(_ c: Clip, _ seconds: Float, into out: inout MotionPose) {
        let x = min(Float(c.n - 1), max(0, seconds * 30)), i = min(c.n - 2, Int(x)), k = x - Float(i), N = bones.count
        if out.q.count != N { out.q = ContiguousArray(repeating: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), count: N) }
        data.withUnsafeBytes { raw in
            let b = raw.baseAddress! + base
            func f(_ o: Int) -> Float { b.loadUnaligned(fromByteOffset: o, as: Float.self) }
            func v(_ o: Int) -> SIMD3<Float> { SIMD3(f(o), f(o + 4), f(o + 8)) }
            func lerp(_ o: Int, _ step: Int) -> SIMD3<Float> { simd_mix(v(o + i * step), v(o + (i + 1) * step), SIMD3(repeating: k)) }
            out.pelvis = lerp(c.at, 12)
            let feet = c.at + c.n * 12
            out.feet = Pair(lerp(feet, 24), lerp(feet + 12, 24))
            let y = feet + c.n * 24
            out.yaw = f(y + i * 4) * (1 - k) + f(y + (i + 1) * 4) * k
            let p = y + c.n * 4 + (k < 0.5 ? i : i + 1) * 2
            out.plant = Pair(b.load(fromByteOffset: p, as: UInt8.self) != 0, b.load(fromByteOffset: p + 1, as: UInt8.self) != 0)
            let q = (b + c.q)
            for j in 0..<N {
                func one(_ fr: Int) -> SIMD4<Float> {
                    let o = (fr * N + j) * 6
                    let s = SIMD3(Float(q.loadUnaligned(fromByteOffset: o, as: Int16.self)), Float(q.loadUnaligned(fromByteOffset: o + 2, as: Int16.self)), Float(q.loadUnaligned(fromByteOffset: o + 4, as: Int16.self))) / 32767
                    return SIMD4(s, sqrt(max(0, 1 - simd_length_squared(s))))
                }
                out.q[j] = MotionPose.mix(simd_quatf(vector: one(i)), simd_quatf(vector: one(i + 1)), k)
            }
        }
    }
}

struct MotionPose {
    var q: ContiguousArray<simd_quatf> = []
    var pelvis = SIMD3<Float>(0, 0.9, 0)
    var feet = Pair(SIMD3<Float>(), SIMD3<Float>())
    var plant = Pair(true, true)
    /// 转身类动作里，整个人转了多少。
    var yaw: Float = 0

    @inline(__always) static func mix(_ a: simd_quatf, _ b: simd_quatf, _ k: Float) -> simd_quatf {
        let y = simd_dot(a.vector, b.vector) < 0 ? -b.vector : b.vector
        return simd_quatf(vector: simd_normalize(a.vector + (y - a.vector) * k))
    }
    /// 不挑近路，照给定的正负混合。两边的正负由 follow 保证一帧接一帧连续，混合才不会中途换边跳一下。
    @inline(__always) static func blend(_ a: simd_quatf, _ b: simd_quatf, _ k: Float) -> simd_quatf {
        let v = a.vector + (b.vector - a.vector) * k
        return simd_length_squared(v) > 1e-6 ? simd_quatf(vector: simd_normalize(v)) : a
    }
    @inline(__always) static func follow(_ q: simd_quatf, _ last: simd_quatf) -> simd_quatf { simd_dot(q.vector, last.vector) < 0 ? simd_quatf(vector: -q.vector) : q }
}

/// 一个人正在演的动作：打底一层（全身），上面可以再盖一层（只管上半身），换动作时自动交叉过渡。
@MainActor
final class Performer {
    enum Stance { case table, chair }
    private struct Track { var clip: MotionLibrary.Clip; var t: Float; var rate: Float; var loop: Bool }

    let lib: MotionLibrary, woman: Bool
    private var now: Track, old: MotionPose?, fade: Float = 0, fadeLeft: Float = 0
    private var top: Track?, topGoal: Float = 0, topIn: Float = 0, topOut: Float = 0.5, topEnd: Float = .infinity
    private(set) var topWeight: Float = 0
    private var fresh = false           // 刚开始过渡：先把旧姿势的正负号跟新的对齐
    private(set) var pose = MotionPose()
    private var a = MotionPose(), b = MotionPose()
    private var lastA: ContiguousArray<simd_quatf> = [], lastB: ContiguousArray<simd_quatf> = []
    private let upper: [Bool]
    /// 自己接着演：坐着时一段演完换下一段，中间插小动作。
    var stance: Stance? = .chair
    /// 还让不让插小动作（手上有活时不插）。
    var handsFree = true
    private var nextBit: Float = .random(in: 3...8)
    private var bag: [String] = [], lastBit = ""
    private(set) var stepped = false

    init?(woman: Bool) {
        guard let l = MotionLibrary.shared, let c = l.clip("sit_chair_idle_neutral_01", woman: woman) else { return nil }
        lib = l; self.woman = woman
        now = Track(clip: c, t: .random(in: 0...(c.seconds * 0.7)), rate: 1, loop: false)
        upper = l.bones.map { b in !["pelvis", "spine"].contains(b) && !b.hasSuffix("thigh") && !b.hasSuffix("calf") && !b.hasSuffix("foot") && !b.hasSuffix("toe0") }
        l.sample(c, now.t, into: &pose)
    }

    /// 换一段打底动作。
    func play(_ name: String, from: Float = 0, rate: Float = 1, fade f: Float = 0.4, loop: Bool = false) {
        guard let c = lib.clip(name, woman: woman) else { return }
        old = pose; fade = max(0.001, f); fadeLeft = f; fresh = true
        now = Track(clip: c, t: from, rate: rate, loop: loop)
        lastA = pose.q; lastB = []
        // 位置马上换成新动作的起点，只有转角慢慢过渡；不然这一帧整个人会闪一下
        lib.sample(c, from, into: &a)
        pose.pelvis = a.pelvis; pose.feet = a.feet; pose.plant = a.plant; pose.yaw = a.yaw
    }
    var time: Float { now.t }
    var length: Float { now.clip.seconds }
    var name: String { String(now.clip.name.dropFirst(2)) }
    var ended: Bool { !now.loop && now.t >= now.clip.seconds }
    func setRate(_ r: Float) { now.rate = r }

    /// 上半身另演一段：说话、听人讲、大笑、挠头。
    func overlay(_ name: String, from: Float? = nil, seconds: Float? = nil, rate: Float = 1, fadeIn: Float = 0.35, fadeOut: Float = 0.5, weight: Float = 1) {
        guard let c = lib.clip(name, woman: woman) else { return }
        let start = from ?? 0
        if topWeight > 0.05 { old = pose; fade = 0.35; fadeLeft = 0.35; fresh = true }                       // 上一段还没退完，先拍下来慢慢换
        top = Track(clip: c, t: start, rate: rate, loop: false)
        lastB = []
        topGoal = weight; topIn = fadeIn; topOut = fadeOut; topWeight = topWeight > 0.05 ? topWeight : 0
        topEnd = min(c.seconds - fadeOut * rate, start + (seconds ?? .infinity) * rate)
    }
    func endOverlay(_ f: Float = 0.4) { topEnd = -1; topOut = f }
    var overlaying: Bool { top != nil }

    /// 坐着时的长动作和小动作。
    private var long: [String] { stance == .table ? ["sit_table_idle_neutral_01", "sit_table_idle_neutral_02", "sit_table_idle_relaxed_01", "sit_table_idle_waiting_01"] : ["sit_chair_idle_neutral_01", "sit_chair_idle_relaxed_01", "sit_chair_idle_waiting_01"] }
    private var bits: [String] {
        stance == .table ? ["sit_table_idle_look_around", "sit_table_idle_scratch_head", "sit_table_idle_touch_face", "sit_table_idle_touch_hair", "sit_table_idle_roll_head", "sit_table_idle_stretch_arms", "sit_table_gestic_thoughtful", "sit_table_idle_yawn"]
            : ["sit_chair_idle_look_around", "sit_chair_idle_scratch_head", "sit_chair_idle_touch_face", "sit_chair_idle_touch_hair", "sit_chair_gestic_thoughtful"]
    }
    func settle(_ s: Stance, fade f: Float = 0.7) {
        guard stance != s else { return }
        stance = s; bag = []
        let n = long.randomElement()!, c = lib.clip(n, woman: woman)!
        play(n, from: .random(in: 0...(c.seconds * 0.6)), fade: f)
    }
    /// 来一个小动作，抽完一轮才重复。
    @discardableResult func bit() -> Bool {
        guard stance != nil, top == nil else { return false }
        if stance == .table {
            let now = CACurrentMediaTime()
            guard now - Self.lastBitAt > 6 else { return false }
            Self.lastBitAt = now
        }
        if bag.isEmpty { bag = bits.shuffled(); if bag.last == lastBit { bag.swapAt(0, bag.count - 1) } }
        lastBit = bag.removeLast()
        overlay(lastBit, rate: .random(in: 0.92...1.08), fadeIn: 0.45, fadeOut: 0.6)
        return true
    }

    /// 某段动作开头、结尾的样子（算站位用）。
    func edge(_ name: String, end: Bool) -> MotionPose? {
        guard let c = lib.clip(name, woman: woman) else { return nil }
        var p = MotionPose(); lib.sample(c, end ? c.seconds : 0, into: &p); return p
    }
    private static var lastBitAt: CFTimeInterval = 0
    /// 往前演一帧。
    func step(_ dt: Float) {
        stepped = true
        now.t += dt * now.rate
        if now.loop { if now.t >= now.clip.seconds { now.t -= now.clip.seconds } }
        else if now.t >= now.clip.seconds - 0.7, let s = stance {                              // 快演完了，接下一段
            let c = long.filter { $0 != name }.randomElement() ?? long[0]
            play(c, from: s == .table ? 0.2 : 0.2, rate: .random(in: 0.94...1.06), fade: 0.7)
        }
        if stance != nil {
            nextBit -= dt
            if nextBit <= 0 {
                // 牌桌上隔得久一点，而且同一时间只有一个人在挠头摸脸，不会四个人一起
                nextBit = stance == .table ? .random(in: 14...34) : .random(in: 7...18)
                if handsFree, !bit() { nextBit = .random(in: 3...7) }
            }
        }
        lib.sample(now.clip, now.t, into: &a)
        if lastA.count == a.q.count { for j in a.q.indices { a.q[j] = MotionPose.follow(a.q[j], lastA[j]) } }
        lastA = a.q
        if var t = top {
            t.t += dt * t.rate
            top = t
            if t.t >= topEnd { topWeight -= dt / topOut; if topWeight <= 0 { topWeight = 0; top = nil } }
            else { topWeight = min(topGoal, topWeight + dt / topIn) }
            if topWeight > 0 {
                lib.sample(t.clip, t.t, into: &b)
                let guide = lastB.count == b.q.count ? lastB : a.q
                for j in b.q.indices { b.q[j] = MotionPose.follow(b.q[j], guide[j]) }
                lastB = b.q
                let w = topWeight * topWeight * (3 - 2 * topWeight)
                for j in a.q.indices where upper[j] { a.q[j] = MotionPose.blend(a.q[j], b.q[j], w) }
            }
        }
        if let o = old, fadeLeft > 0 {
            fadeLeft -= dt
            if fresh { fresh = false; for j in a.q.indices { old!.q[j] = MotionPose.follow(o.q[j], a.q[j]) } }
            let o = old!
            let x = max(0, fadeLeft / fade), w = x * x * (3 - 2 * x)
            for j in a.q.indices { a.q[j] = MotionPose.blend(a.q[j], o.q[j], w) }
            if fadeLeft <= 0 { old = nil }
        }
        swap(&pose, &a)
    }
    func take() { stepped = false }
}
