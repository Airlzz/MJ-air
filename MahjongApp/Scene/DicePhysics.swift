import simd

/// 两颗骰子的刚体模拟：重力、八个角碰桌面和围边、摩擦、互相撞。先算完整段再放，
/// 结果停在哪一面，就把骰子整体换个朝向（正方体怎么换看着都一样），让朝上的点数是要的那个。
struct DiceRoll {
    struct Pose { var p: SIMD3<Float>; var q: simd_quatf }
    private(set) var frames: [[Pose]] = [[], []]        // 每秒 120 帧
    /// 第几秒撞了一下，多响。
    private(set) var hits: [(t: Float, loud: Float)] = []
    var seconds: Float { Float(max(1, frames[0].count) - 1) / 120 }

    enum Wall { case round(Float), box(Float) }
    private struct Body { var p, v: SIMD3<Float>; var q: simd_quatf; var w: SIMD3<Float> }

    /// kicks：骰子机底盘震几下（时刻、力度）。floor 是桌面高度。
    init(from: [Pose], velocity: [SIMD3<Float>], spin: [SIMD3<Float>], floor: Float, wall: Wall, kicks: [(Float, Float)] = [], show values: [Int]) {
        let h: Float = 0.008, dt: Float = 1.0 / 960, bounce: Float = 0.36, mu: Float = 0.32, inv: Float = 6 / (4 * h * h)
        var b = (0..<2).map { Body(p: from[$0].p, v: velocity[$0], q: from[$0].q, w: spin[$0]) }
        var t: Float = 0, still: Float = 0, k = 0, n = 0, lastHit: Float = -1
        let corners = (0..<8).map { SIMD3<Float>($0 & 1 == 0 ? -h : h, $0 & 2 == 0 ? -h : h, $0 & 4 == 0 ? -h : h) }
        var hits: [(t: Float, loud: Float)] = [], inside = [false, false]
        while t < 4.5 {
            if n % 8 == 0 { for i in 0..<2 { frames[i].append(Pose(p: b[i].p, q: b[i].q)) } }
            n += 1; t += dt
            if k < kicks.count, t >= kicks[k].0 {                                  // 底盘一震，骰子蹦起来
                let f = kicks[k].1; k += 1
                for i in 0..<2 where b[i].p.y < floor + h * 2.2 {
                    b[i].v += [.random(in: -0.35...0.35) * f, .random(in: 0.55...0.80) * f, .random(in: -0.35...0.35) * f]
                    b[i].w += [.random(in: -38...38) * f, .random(in: -20...20) * f, .random(in: -38...38) * f]
                }
            }
            for i in 0..<2 {
                b[i].v.y -= 9.8 * dt
                b[i].v *= 1 - 0.15 * dt; b[i].w *= 1 - 0.5 * dt
                b[i].p += b[i].v * dt
                let a = simd_length(b[i].w)
                if a > 1e-4 { b[i].q = simd_normalize(simd_quatf(angle: a * dt, axis: b[i].w / a) * b[i].q) }
                func contact(_ r: SIMD3<Float>, _ nrm: SIMD3<Float>, _ deep: Float) {
                    let vel = b[i].v + simd_cross(b[i].w, r), vn = simd_dot(vel, nrm)
                    if vn < 0 {
                        let rn = simd_cross(r, nrm), e = vn < -0.12 ? bounce : 0
                        let jn = -(1 + e) * vn / (1 + inv * simd_length_squared(rn))
                        b[i].v += nrm * jn; b[i].w += inv * simd_cross(r, nrm * jn)
                        let v2 = b[i].v + simd_cross(b[i].w, r), vt = v2 - nrm * simd_dot(v2, nrm), s = simd_length(vt)
                        if s > 1e-4 {
                            let d = vt / s, rt = simd_cross(r, d), jt = min(mu * jn, s / (1 + inv * simd_length_squared(rt)))
                            b[i].v -= d * jt; b[i].w -= inv * simd_cross(r, d * jt)
                        }
                        if vn < -0.22, t - lastHit > 0.035 { hits.append((t, min(1, -vn / 1.6))); lastHit = t }
                    }
                    b[i].p += nrm * deep * 0.35
                }
                for c in corners {
                    let r = b[i].q.act(c), x = b[i].p + r
                    if x.y < floor { contact(r, [0, 1, 0], floor - x.y) }
                    switch wall {
                    case .round(let R):
                        let f = sqrt(x.x * x.x + x.z * x.z)
                        if f > R { contact(r, [-x.x / f, 0, -x.z / f], f - R) }
                    case .box(let R):
                        if !inside[i] { inside[i] = max(abs(b[i].p.x), abs(b[i].p.z)) < R - 0.02; continue }
                        if x.y > floor + 0.05 { continue }
                        if x.x > R { contact(r, [-1, 0, 0], x.x - R) } else if x.x < -R { contact(r, [1, 0, 0], -R - x.x) }
                        if x.z > R { contact(r, [0, 0, -1], x.z - R) } else if x.z < -R { contact(r, [0, 0, 1], -R - x.z) }
                    }
                }
            }
            // 两颗互撞
            let d = b[0].p - b[1].p, l = simd_length(d), gap: Float = h * 2.35
            if l < gap, l > 1e-5 {
                let u = d / l, rel = simd_dot(b[0].v - b[1].v, u)
                b[0].p += u * (gap - l) * 0.25; b[1].p -= u * (gap - l) * 0.25
                if rel < 0 {
                    let j = -(1 + bounce) * rel / 2
                    b[0].v += u * j; b[1].v -= u * j
                    let kick = SIMD3<Float>(.random(in: -1...1), .random(in: -1...1), .random(in: -1...1)) * j * 40
                    b[0].w += kick; b[1].w -= kick
                    if rel < -0.2, t - lastHit > 0.035 { hits.append((t, min(0.8, -rel / 1.4))); lastHit = t }
                }
            }
            let quiet = (0..<2).allSatisfy { simd_length(b[$0].v) < 0.03 && simd_length(b[$0].w) < 1.6 && b[$0].p.y < floor + h * 1.2 }
            still = quiet ? still + dt : 0
            if still > 0.10, k >= kicks.count { break }
        }
        self.hits = hits
        for i in 0..<2 {
            // 停稳后的朝向：扶正到最近的一面，再换算点数
            let end = b[i].q, axes = [SIMD3<Float>(1, 0, 0), [0, 1, 0], [0, 0, 1]].map { end.act($0) }
            let k = (0..<3).max { abs(axes[$0].y) < abs(axes[$1].y) }!, up = axes[k].y > 0 ? axes[k] : -axes[k]
            let flat = simd_normalize(simd_quatf(from: up, to: [0, 1, 0]) * end)
            let side = flat.act([[0, 1, 0], [0, 0, 1], [1, 0, 0]][k]), yaw = atan2(-side.z, side.x)
            let swap = simd_normalize(flat.inverse * simd_quatf(angle: yaw, axis: [0, 1, 0]) * TileFactory.dieRotation(showing: values[i], yaw: 0))
            let count = frames[i].count, tail = min(16, count)
            for f in 0..<count {
                var q = frames[i][f].q
                if f >= count - tail { q = simd_slerp(q, flat, Float(f - (count - tail) + 1) / Float(tail)) }
                frames[i][f].q = simd_normalize(q * swap)
            }
            if let last = frames[i].last {
                let y = floor + h
                for f in max(0, count - tail)..<count { frames[i][f].p.y += (y - last.p.y) * Float(f - (count - tail) + 1) / Float(tail) }
            }
        }
    }
    func at(_ t: Float, _ i: Int) -> Pose {
        let x = max(0, min(Float(frames[i].count - 1), t * 120)), a = Int(x), b = min(a + 1, frames[i].count - 1), k = x - Float(a)
        return Pose(p: simd_mix(frames[i][a].p, frames[i][b].p, SIMD3(repeating: k)), q: simd_slerp(frames[i][a].q, frames[i][b].q, k))
    }
}
