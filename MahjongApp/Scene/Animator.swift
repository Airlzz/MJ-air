import RealityKit
import Foundation

/// 逐帧驱动的补间动画：位置走抛物线（出牌时牌会“飞”起来再落下）、旋转用球面插值。
/// 每个动画都可以 await，按顺序编排就像导演分镜。
@MainActor
final class Animator {
    /// reach：真人伸手（最小加加速度曲线，前 40% 达到最快，收尾慢慢对准）；hit：越来越快地拍下去。
    enum Ease { case linear, easeOut, easeInOut, drop, reach, hit }

    private struct Tween {
        let entity: Entity
        let from: Transform
        let to: Transform
        let start: TimeInterval
        let duration: TimeInterval
        let arc: Float
        let bow: SIMD3<Float>
        let ease: Ease
        var continuation: CheckedContinuation<Void, Never>?
        var onLand: (() -> Void)?
    }

    private var tweens: [ObjectIdentifier: Tween] = [:]
    private var custom: [UUID: (TimeInterval) -> Bool] = [:]
    private(set) var time: TimeInterval = 0
    /// 调试 MJ_SLOW=0.5：慢放录像，再加速回来，机器忙的时候也能录到不丢帧的画面。
    private static let slow = ProcessInfo.processInfo.environment["MJ_SLOW"].flatMap(Double.init) ?? 1
    /// 全局速度（托管/快进时调高）。
    var speed: Double = 1

    func update(_ dt: TimeInterval) {
        time += min(dt, 0.12) * speed * Self.slow          // 从后台回来那一帧间隔很长，别让动画跳过去
        var finished: [ObjectIdentifier] = []
        for (key, tw) in tweens {
            let raw = tw.duration <= 0 ? 1 : (time - tw.start) / tw.duration
            if raw < 0 { continue }
            let t = Float(min(1, raw))
            let e = Self.apply(tw.ease, t)
            var tr = Transform()
            tr.translation = simd_mix(tw.from.translation, tw.to.translation, SIMD3(repeating: e))
            let hump = sin(Float.pi * (tw.ease == .reach ? e : t))
            tr.translation.y += hump * tw.arc
            tr.translation += tw.bow * hump
            tr.rotation = simd_slerp(tw.from.rotation, tw.to.rotation, e)
            tr.scale = simd_mix(tw.from.scale, tw.to.scale, SIMD3(repeating: e))
            tw.entity.transform = tr
            if raw >= 1 { finished.append(key) }
        }
        for key in finished {
            if let tw = tweens.removeValue(forKey: key) {
                tw.entity.transform = tw.to
                tw.onLand?()
                tw.continuation?.resume()
            }
        }
        for (id, step) in custom where step(time) == false {
            custom.removeValue(forKey: id)
        }
    }

    static func apply(_ ease: Ease, _ t: Float) -> Float {
        switch ease {
        case .linear: return t
        case .easeOut: return 1 - pow(1 - t, 3)
        case .easeInOut: return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        case .drop:
            // 落下时最后轻轻一顿（牌落在台呢上的感觉）
            let e = 1 - pow(1 - t, 2.2)
            return e
        case .reach:
            let u = pow(t, 0.82)
            return u * u * u * (10 - 15 * u + 6 * u * u)
        case .hit: return pow(t, 2.1)
        }
    }

    /// 移动并等待结束。
    func move(_ entity: Entity, to target: Transform, duration: TimeInterval, arc: Float = 0, bow: SIMD3<Float> = .zero,
              ease: Ease = .easeInOut, delay: TimeInterval = 0, onLand: (() -> Void)? = nil) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            schedule(entity, to: target, duration: duration, arc: arc, bow: bow, ease: ease, delay: delay, onLand: onLand, continuation: cont)
        }
    }

    /// 移动但不等待。
    func launch(_ entity: Entity, to target: Transform, duration: TimeInterval, arc: Float = 0, bow: SIMD3<Float> = .zero,
                ease: Ease = .easeInOut, delay: TimeInterval = 0, onLand: (() -> Void)? = nil) {
        schedule(entity, to: target, duration: duration, arc: arc, bow: bow, ease: ease, delay: delay, onLand: onLand, continuation: nil)
    }

    private func schedule(_ entity: Entity, to target: Transform, duration: TimeInterval, arc: Float, bow: SIMD3<Float>, ease: Ease,
                          delay: TimeInterval, onLand: (() -> Void)?, continuation: CheckedContinuation<Void, Never>?) {
        let key = ObjectIdentifier(entity)
        if var old = tweens.removeValue(forKey: key) {
            old.continuation?.resume()
            old.continuation = nil
        }
        if duration <= 0 && delay <= 0 {
            entity.transform = target
            onLand?()
            continuation?.resume()
            return
        }
        tweens[key] = Tween(entity: entity, from: entity.transform, to: target, start: time + delay,
                            duration: duration, arc: arc, bow: bow, ease: ease, continuation: continuation, onLand: onLand)
    }

    /// 停在原地，不再动。
    func stop(_ entity: Entity) {
        if let old = tweens.removeValue(forKey: ObjectIdentifier(entity)) { old.continuation?.resume() }
    }

    /// 自定义逐帧动画，返回 false 时结束。
    func every(_ step: @escaping (TimeInterval) -> Bool) {
        custom[UUID()] = step
    }

    func wait(_ seconds: TimeInterval) async {
        let target = time + seconds
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var done = false
            every { now in
                if !done && now >= target {
                    done = true
                    cont.resume()
                    return false
                }
                return !done
            }
        }
    }

    var isIdle: Bool { tweens.isEmpty }
}
