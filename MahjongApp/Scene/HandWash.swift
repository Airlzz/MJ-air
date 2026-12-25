import RealityKit
import Foundation
import MahjongCore

/// 手搓洗牌：四双手在桌上把牌搓开，各人码两排、叠起来、推出去，庄家把骰子抓在手里抛出去。
/// 你的手跟着手指走：在屏幕上搓，桌上的牌就跟着动。
extension TableScene {

    private struct Chip { var p: SIMD2<Float>; var v = SIMD2<Float>.zero; var yaw: Float; var spin: Float = 0; let e: Entity; let lift: Float }

    // MARK: 搓牌

    func handShuffleAndBuild(wallTiles: [Tile], dealer: Int, dice values: [Int]) async {
        let top = Dim.tableY
        for s in 0..<4 { settle(s) }
        seats = Array(repeating: SeatModel(), count: 4)                 // 牌面立刻全部收起，扣着的时候谁也看不见
        discardPlacement = [:]; horses = []; horseHits = []; selected = nil; raised = []
        buildWall(tiles: wallTiles, dealer: dealer, dice: values)
        let mode = cameraMode
        if mode != .free { animator.launch(camera, to: Self.debugCamera?.0 ?? Self.look(from: [0, top + 0.72, 0.60], at: [0, top, 0.02]), duration: 0.9, ease: .easeInOut) }
        for (i, d) in dice.enumerated() {                               // 骰子先放到庄家手边
            animator.launch(d, to: Transform(rotation: d.orientation, translation: world(dealer, diceHome(i), Self.upright).translation), duration: 0.5, arc: 0.03)
        }

        // 1. 把桌上的牌都扣过来，往中间推
        var chips: [Chip] = []
        let fresh = !entities.values.contains { $0.position.y > top - 0.05 }
        for (k, t) in wallTiles.enumerated() {
            guard let e = entities[t.id] else { continue }
            var p = SIMD2(e.position.x, e.position.z) * 0.62 + SIMD2(Float.random(in: -0.05...0.05), Float.random(in: -0.05...0.05))
            if fresh || e.position.y < top - 0.05 {                     // 刚开台：一整副倒在桌上
                let r = 0.33 * sqrt(Float.random(in: 0...1)), a = Float.random(in: 0...(2 * .pi))
                p = [cos(a) * r, sin(a) * r]
                e.position = [p.x, top + Dim.tileD / 2, p.y]
                e.orientation = simd_quatf(angle: a * 3, axis: [0, 1, 0]) * Self.faceDown
            }
            let yaw = Float.random(in: 0...(2 * .pi)), lift = Float(k % 4) * 0.0005
            chips.append(Chip(p: p, yaw: yaw, e: e, lift: lift))
            animator.launch(e, to: chipTransform(p, yaw, lift), duration: Double.random(in: 0.45...0.75), arc: Float.random(in: 0.01...0.045), ease: .easeInOut, delay: Double.random(in: 0...0.35))
        }
        SoundEngine.shared.play(.pushTiles)
        for s in 0..<characters.count { for side in 0..<2 { characters[s].setGrip(side, 0.12); characters[s].setRoll(side, 0) } }
        await animator.wait(1.1)

        // 2. 八只手画着圈搓
        washing = true
        washTouch = nil
        washTouchAt = -9
        let t0 = animator.time
        var last = t0, noise: Float = 0
        let phases = (0..<8).map { _ in Float.random(in: 0...(2 * .pi)) }
        let speeds = (0..<8).map { k in Float.random(in: 4.6...6.4) * (k % 2 == 0 ? 1 : -1) }
        // 从手现在待的地方伸过去，别一上来就瞬移到圈上
        var hands = [SIMD2<Float>](repeating: .zero, count: 8), height = [Float](repeating: top + Dim.tileD + 0.016, count: 8)
        for s in 0..<min(4, characters.count) { for side in 0..<2 { let e = characters[s].effectors[side].position; hands[s * 2 + side] = [e.x, e.z]; height[s * 2 + side] = e.y } }
        var turns = [Float](repeating: 0, count: 8), nextLook = [Double](repeating: 0, count: 4)
        let minimum = 5.2, longest = 14.0
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var done = false
            animator.every { [weak self] now in
                guard let self, !done else { return false }
                let dt = Float(min(0.04, max(0.001, now - last)))
                last = now
                let t = Float(now - t0)
                var hv = [SIMD2<Float>](repeating: .zero, count: 8)
                for s in 0..<min(4, self.characters.count) {
                    let c = self.characters[s], q = Self.seatRotation(s)
                    for side in 0..<2 {
                        // 忽快忽慢、圈有大有小，有时停一下拢拢外圈的牌
                        let k = s * 2 + side, f = Float(k), slow = sin(t * 0.83 + f * 2.1) + 0.6 * sin(t * 1.71 + f)
                        turns[k] += speeds[k] * (1 + 0.30 * slow) * dt
                        let a = phases[k] + turns[k], big = 1 + 0.32 * sin(t * 1.27 + f * 1.7), out = max(0, sin(t * 0.61 + f * 1.3) - 0.72) * 3.4
                        let reach = 0.20 + 0.055 * sin(t * 0.9 + Float(k))                       // 时远时近，牌才搓得匀
                        var local = SIMD3<Float>((side == 0 ? -0.125 : 0.125) * (1 + 0.55 * out) + cos(a) * 0.082 * big, 0, reach + sin(a) * 0.066 * big + 0.05 * out)
                        if s == self.humanSeat, let touch = self.washTouch, now - self.washTouchAt < 0.35 {
                            let main = touch.x < -0.02 ? 0 : 1                                   // 手指在哪边就用哪只手，另一只跟着搓
                            if side == main { local = touch } else { local = [-touch.x * 0.8 + (side == 0 ? -0.05 : 0.05), 0, touch.z + 0.05] }
                        }
                        let w = q.act(local)
                        var goal = SIMD2(w.x, w.z)
                        goal = simd_clamp(goal, SIMD2(repeating: -0.37), SIMD2(repeating: 0.37))
                        let old = hands[k], u = min(1, t / 0.7), ease = u * u * (3 - 2 * u)
                        hands[k] = old + (goal - old) * min(1, dt * (0.8 + 15.2 * ease))
                        hv[k] = (hands[k] - old) / dt
                        let low = top + Dim.tileD + 0.016 + 0.004 * sin(a * 2)
                        height[k] += (max(low, low + 0.05 * (1 - ease)) - height[k]) * min(1, dt * (1.5 + 14.5 * ease))      // 先悬着伸过去，再落到牌上
                        c.effectors[side].position = [hands[k].x, height[k], hands[k].y]
                    }
                    if now > nextLook[s] {                                                       // 多半看着手里，时不时抬头跟人搭句话
                        nextLook[s] = now + .random(in: 0.9...2.2)
                        let other = (0..<4).filter { $0 != s }.randomElement()!
                        if Float.random(in: 0...1) < 0.34 {
                            c.lookTarget = self.characters[other].mouthPoint + [0, 0.05, 0]
                            if s != self.humanSeat, Bool.random() { c.talk(.random(in: 0.7...1.6)); c.setMood(.random(in: 0.3...1), seconds: 1.6) }
                        } else { let w = q.act([.random(in: -0.15...0.15), 0, .random(in: 0.05...0.28)]); c.lookTarget = [w.x, top, w.z] }
                        c.setPosture(.random(in: -0.03...0.07), seconds: 1.8)
                    }
                }
                noise += self.stir(&chips, hands, hv, dt) * dt
                while noise > 0.055 {                                                             // 动得越厉害，哗啦声越密
                    noise -= 0.055
                    SoundEngine.shared.play(Float.random(in: 0...1) < 0.82 ? .clack : .tileSlide, seat: Int.random(in: 0..<4), volume: Float.random(in: 0.12...0.42))
                }
                let rubbing = now - self.washTouchAt < 0.9
                if (Double(t) > minimum && !rubbing) || Double(t) > longest { done = true; cont.resume(); return false }
                return true
            }
        }
        washing = false
        washTouch = nil

        // 3. 码牌
        await buildWallsByHand(&chips)
        for s in 0..<characters.count { relax(s, side: 0); relax(s, side: 1, delay: 0.08) }
        if cameraMode != .free { applyCamera(cameraMode) }
        await animator.wait(0.35)
    }

    private func chipTransform(_ p: SIMD2<Float>, _ yaw: Float, _ lift: Float) -> Transform {
        Transform(rotation: simd_quatf(angle: yaw, axis: [0, 1, 0]) * Self.faceDown, translation: [p.x, Dim.tableY + Dim.tileD / 2 + 0.0003 + lift, p.y])
    }

    /// 一步物理：手掌带着附近的牌走，牌和牌互相推开。返回这一刻的热闹程度。
    private func stir(_ c: inout [Chip], _ hands: [SIMD2<Float>], _ hv: [SIMD2<Float>], _ dt: Float) -> Float {
        let R: Float = 0.078, gap: Float = 0.037, edge: Float = 0.392
        var busy: Float = 0
        let drag = exp(-5.5 * dt)
        for i in c.indices {
            for k in hands.indices {
                let d = c[i].p - hands[k], l = simd_length(d)
                guard l < R else { continue }
                let f = 1 - (l / R) * (l / R)
                c[i].v += (hv[k] * 0.92 - c[i].v) * min(1, f * dt * 26)
                c[i].spin += (d.x * hv[k].y - d.y * hv[k].x) * f * dt * 900
            }
            c[i].v *= drag
            c[i].spin *= drag
            c[i].p += c[i].v * dt
            c[i].yaw += c[i].spin * dt
        }
        // 网格找邻居，两轮松弛
        let cell: Float = 0.038, n = 24
        for _ in 0..<2 {
            var grid = [[Int]](repeating: [], count: n * n)
            func key(_ p: SIMD2<Float>) -> (Int, Int) { (min(n - 1, max(0, Int((p.x + 0.456) / cell))), min(n - 1, max(0, Int((p.y + 0.456) / cell)))) }
            for i in c.indices { let k = key(c[i].p); grid[k.1 * n + k.0].append(i) }
            for i in c.indices {
                let k = key(c[i].p)
                for y in max(0, k.1 - 1)...min(n - 1, k.1 + 1) {
                    for x in max(0, k.0 - 1)...min(n - 1, k.0 + 1) {
                        for j in grid[y * n + x] where j > i {
                            var d = c[i].p - c[j].p
                            var l = simd_length(d)
                            if l < 1e-5 { d = [0.001, 0.0007]; l = 0.0012 }
                            guard l < gap else { continue }
                            let push = d / l * (gap - l) * 0.5
                            c[i].p += push; c[j].p -= push
                            let rel = simd_length(c[i].v - c[j].v)
                            busy += rel
                            let m = (c[i].v + c[j].v) / 2
                            c[i].v += (m - c[i].v) * 0.12; c[j].v += (m - c[j].v) * 0.12
                            c[i].spin += rel * Float.random(in: -5...5); c[j].spin += rel * Float.random(in: -5...5)
                        }
                    }
                }
                c[i].p = simd_clamp(c[i].p, SIMD2(repeating: -edge), SIMD2(repeating: edge))
            }
        }
        for x in c { x.e.transform = chipTransform(x.p, x.yaw, x.lift) }
        return min(1.6, busy * 0.05)
    }

    // MARK: 码牌墙

    private struct Slot { let id: Int; let x: Float; let upper: Bool; let final: Transform }

    private func buildWallsByHand(_ chips: inout [Chip]) async {
        // 牌都扣着、长得一样：每家就近拿牌，再把实体换过去，画面上看不出来，牌墙顺序仍是洗好的那副
        var slots = [[Slot]](repeating: [], count: 4)
        for (id, tr) in wallTransforms {
            for s in 0..<4 {
                let l = Self.seatRotation(s).inverse.act(tr.translation - [0, Dim.tableY, 0])
                if l.z > 0.28, abs(l.x) < 0.30 { slots[s].append(Slot(id: id, x: l.x, upper: l.y > Dim.tileD, final: tr)); break }
            }
        }
        var free = chips.map { ($0.p, $0.yaw, $0.lift) }
        var mine = [[(SIMD2<Float>, Float, Float)]](repeating: [], count: 4)
        while !free.isEmpty {
            var moved = false
            for s in 0..<4 where mine[s].count < slots[s].count && !free.isEmpty {
                let q = Self.seatRotation(s).inverse
                let k = free.indices.max { a, b in
                    let x = q.act([free[a].0.x, 0, free[a].0.y]), y = q.act([free[b].0.x, 0, free[b].0.y])
                    return x.z - abs(x.x) * 0.35 < y.z - abs(y.x) * 0.35
                }!
                mine[s].append(free.remove(at: k))
                moved = true
            }
            if !moved { break }
        }
        var jobs: [Task<Void, Never>] = []
        for s in 0..<4 {
            let q = Self.seatRotation(s).inverse
            let lower = slots[s].filter { !$0.upper }.sorted { $0.x < $1.x }, upper = slots[s].filter(\.upper).sorted { $0.x < $1.x }
            func byX(_ a: ArraySlice<(SIMD2<Float>, Float, Float)>) -> [(SIMD2<Float>, Float, Float)] { a.sorted { q.act([$0.0.x, 0, $0.0.y]).x < q.act([$1.0.x, 0, $1.0.y]).x } }
            for (row, take) in [(lower, byX(mine[s].prefix(lower.count))), (upper, byX(mine[s].dropFirst(lower.count)))] {
                for (sl, at) in zip(row, take) { entities[sl.id]?.transform = chipTransform(at.0, at.1, at.2) }
            }
            jobs.append(Task { [weak self] in await self?.stack(s, lower: lower, upper: upper) })
        }
        for j in jobs { await j.value }
    }

    /// 一家码自己的墙：两只手一把一把往身前归拢成两排，压齐，双手夹起上面那排叠上去，再整条推出去。
    private func stack(_ s: Int, lower: [Slot], upper: [Slot]) async {
        guard s < characters.count else { return }
        let c = characters[s], D = Dim.tileD, near: Float = 0.352, far: Float = near - Dim.tileH - 0.002
        let tempo = c.habit.tempo * Double.random(in: 0.92...1.1)
        await animator.wait(Double.random(in: 0...0.25))
        for (row, z) in [(lower, near), (upper, far)] {
            let mid = row.count / 2
            // 左手归左半边，右手归右半边，同时进行
            var jobs: [Task<Void, Never>] = []
            for side in 0..<2 {
                let half = side == 0 ? Array(row[..<mid]) : Array(row[mid...].reversed())
                let groups = stride(from: 0, to: half.count, by: 5).map { Array(half[$0..<min(half.count, $0 + 5)]) }.reversed()
                jobs.append(Task { [weak self] in
                    guard let self else { return }
                    for g in groups {
                        let es = g.compactMap { sl in self.entities[sl.id].map { ($0, self.world(s, [sl.x, D / 2 + 0.0003, z], Self.faceDown)) } }
                        guard !es.isEmpty else { continue }
                        let from = es.reduce(SIMD3<Float>()) { $0 + $1.0.position } / Float(es.count)
                        await self.reach(s, side: side, to: from + [0, -0.012, 0], arc: 0.006, hurry: 0.62 * tempo)
                        c.setGrip(side, 0.2)
                        SoundEngine.shared.play(.tileSlide, seat: s, volume: 0.35)
                        await self.carry(s, side: side, tiles: es, arc: 0, duration: Double.random(in: 0.26...0.36) * tempo)
                        SoundEngine.shared.play(.clack, seat: s, volume: 0.4)
                    }
                })
            }
            for j in jobs { await j.value }
            // 两头往中间一夹，压齐
            await hands(s, x: 0.02 + abs(row.first?.x ?? 0.27), z: z, y: 0.035, 0.20 * tempo)
            await hands(s, x: 0.008 + abs(row.first?.x ?? 0.27), z: z, y: 0.035, 0.10)
            SoundEngine.shared.play(.clack, seat: s, volume: 0.5)
        }
        // 双手夹住外面那排，抬起来叠到里面那排上
        let span = 0.012 + abs(upper.first?.x ?? 0.27)
        for side in 0..<2 { c.setRoll(side, 0.8); c.setGrip(side, 0.25) }
        await hands(s, x: span, z: far, y: 0.030, 0.16 * tempo)
        let up: [(Entity, SIMD3<Float>)] = upper.compactMap { sl in entities[sl.id].map { ($0, [sl.x, D * 1.5 + 0.0006, near]) } }
        for (e, l) in up { animator.launch(e, to: world(s, [l.x, 0.062, (far + near) / 2], Self.faceDown), duration: 0.24 * tempo, ease: .easeInOut) }
        await hands(s, x: span, z: (far + near) / 2, y: 0.070, 0.24 * tempo)
        for (e, l) in up { animator.launch(e, to: world(s, l, Self.faceDown), duration: 0.17 * tempo, ease: .hit) }
        await hands(s, x: span, z: near, y: 0.046, 0.17 * tempo)
        SoundEngine.shared.play(.pushDown, seat: s, volume: 0.6)
        await animator.wait(Double.random(in: 0.05...0.18))
        // 整条往前推
        SoundEngine.shared.play(.tileSlide, seat: s, volume: 0.6)
        for sl in lower + upper { if let e = entities[sl.id] { animator.launch(e, to: sl.final, duration: 0.34 * tempo, ease: .easeOut) } }
        await hands(s, x: 0.16, z: 0.330, y: 0.040, 0.34 * tempo)
        for side in 0..<2 { relax(s, side: side) }
    }

    /// 两只手对称移动。
    private func hands(_ s: Int, x: Float, z: Float, y: Float, _ t: TimeInterval) async {
        let c = characters[s]
        c.lookTarget = world(s, [0, 0, z], Self.upright).translation
        animator.launch(c.effectors[0], to: Transform(translation: world(s, [-x, y, z], Self.upright).translation), duration: t, ease: .easeInOut)
        await animator.move(c.effectors[1], to: Transform(translation: world(s, [x, y, z], Self.upright).translation), duration: t, ease: .easeInOut)
    }

    // MARK: 抛骰子

    private func diceHome(_ i: Int) -> SIMD3<Float> { [0.335 + Float(i) * 0.020, 0.008, 0.335 + Float(i) * 0.012] }

    /// 庄家抓起两颗骰子，在手心里摇几下，往桌子中间一抛；骰子落桌弹几下、滚一段才停。
    func throwDice(_ values: [Int], dealer: Int, flick: SIMD2<Float>?) async {
        let top = Dim.tableY, mode = cameraMode
        guard characters.count == 4 else { return }
        let c = characters[dealer]
        settle(dealer)
        let home = world(dealer, [0.345, 0.008, 0.341], Self.upright).translation
        await reach(dealer, to: home - [0, 0.012, 0], hurry: 0.9)
        SoundEngine.shared.play(.clack, seat: dealer, volume: 0.25)
        // 摇：骰子藏在半握的手里跟着晃
        c.setRoll(1, 0.55); c.setGrip(1, 0.9)
        let hold = world(dealer, [0.17, 0.135, 0.33], Self.upright).translation
        for d in dice { animator.launch(d, to: Transform(rotation: d.orientation, translation: hold - [0, 0.012, 0]), duration: 0.32, arc: 0.03) }
        await animator.move(c.effectors[1], to: Transform(translation: hold), duration: 0.32, arc: 0.03, ease: .reach)
        c.lookTarget = [0, top, 0]
        let q = Self.seatRotation(dealer)
        // 手腕带着摇：五六下，有轻有重，骰子在手心里自己打转
        watch([0, top, 0], except: dealer)
        let t0 = animator.time, long = Double.random(in: 0.85...1.25), beat = Float.random(in: 5.0...6.2)
        var tick = 0
        let axes = [simd_normalize(SIMD3<Float>(0.4, 1, -0.3)), simd_normalize(SIMD3<Float>(-0.7, 0.3, 0.8))], start = dice.map(\.orientation)
        func palm(_ o: SIMD3<Float>, _ i: Int) -> SIMD3<Float> { o - q.act([Float(i) * 0.015 - 0.0075, 0.014, 0]) }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var done = false
            animator.every { [weak self] now in
                guard let self, !done else { return false }
                let t = Float(now - t0), a = t * beat * 2 * .pi, w = ease(0, 0.18, t) * (0.72 + 0.28 * sin(t * 4.1))
                // 上下为主，带一点画圈
                let o = hold + q.act([sin(a * 0.5) * 0.010, -cos(a) * 0.020 + 0.020, sin(a + 0.8) * 0.009]) * w
                c.effectors[1].position = o
                for (i, d) in self.dice.enumerated() {
                    let r = Float(i) * 1.9
                    d.position = palm(o, i) + [sin(a * 1.3 + r) * 0.004, abs(sin(a + r)) * 0.005, cos(a * 1.1 + r) * 0.004]
                    d.orientation = simd_quatf(angle: a * (i == 0 ? 1.7 : -1.4), axis: axes[i]) * start[i]
                }
                if Int(a / (2 * .pi)) > tick { tick += 1; SoundEngine.shared.play(.clack, seat: dealer, volume: .random(in: 0.14...0.26)) }
                if t >= Float(long) { done = true; cont.resume(); return false }
                return true
            }
        }
        // 先往回收一点，再甩出去
        if Self.debugCamera == nil, mode != .free { animator.launch(camera, to: Self.look(from: [0.03, top + 0.42, 0.40], at: [0, top, -0.02]), duration: 0.8, ease: .easeInOut) }
        let aim = flick.map { SIMD3<Float>(max(-0.14, min(0.14, $0.x * 0.14)), 0, -max(0.02, min(0.16, $0.y * 0.16)) + 0.04) } ?? [Float.random(in: -0.07...0.07), 0, Float.random(in: -0.09...0.04)]
        let back = hold + q.act([0.03, 0.045, 0.055]), out = hold + q.act([-0.05, 0.035, -0.11])
        for (i, d) in dice.enumerated() { animator.launch(d, to: Transform(rotation: d.orientation, translation: palm(back, i)), duration: 0.20, ease: .easeInOut) }
        c.setPosture(0.06, seconds: 0.8)
        await animator.move(c.effectors[1], to: Transform(translation: back), duration: 0.20, ease: .easeInOut)
        for (i, d) in dice.enumerated() { animator.launch(d, to: Transform(rotation: d.orientation, translation: palm(out, i)), duration: 0.15, ease: .hit) }
        await animator.move(c.effectors[1], to: Transform(translation: out), duration: 0.15, ease: .hit)
        c.setGrip(1, 0); c.setRoll(1, 0.1)
        // 手顺着甩出去的劲再送一段，才收回来
        animator.launch(c.effectors[1], to: Transform(translation: out + q.act([-0.03, 0.02, -0.075])), duration: 0.28, ease: .easeOut)
        Task { [weak self] in await self?.animator.wait(0.42); self?.relax(dealer) }
        let goal = q.act(aim), flight: Float = 0.34, spots = dice.map(\.position)
        let v = spots.enumerated().map { i, p -> SIMD3<Float> in
            let to = SIMD3(goal.x, 0, goal.z) * 0.55 + q.act([Float(i) * 0.05 - 0.025, 0, 0.05]) - SIMD3(p.x, 0, p.z)
            return to / flight * Float.random(in: 0.92...1.08) + [0, 9.8 * flight / 2 - (p.y - top) / flight + .random(in: 0...0.15), 0]
        }
        let forward = q.act([0, 0, -1]), roll = simd_cross([0, 1, 0], forward)
        let r = DiceRoll(from: dice.map { .init(p: $0.position, q: $0.orientation) }, velocity: v,
                         spin: (0..<2).map { _ in roll * Float.random(in: 24...40) + [.random(in: -14...14), .random(in: -14...14), .random(in: -14...14)] }, floor: top, wall: .box(0.235), show: values)
        await play(r, speed: 0.82)
        react(to: values, dealer: dealer)
        await animator.wait(1.0)
        for x in characters { x.lookTarget = nil }
        if cameraMode != .free { applyCamera(cameraMode) }
        // 点完数，骰子推到一边，不占河
        for (i, d) in dice.enumerated() {
            animator.launch(d, to: Transform(rotation: d.orientation, translation: [Float(i) * 0.024 - 0.012, top + 0.008, Float(i) * 0.012 - 0.006]), duration: 0.5, ease: .easeInOut, delay: 0.3)
        }
        await animator.wait(0.6)
    }

    // MARK: 手指 → 桌面

    /// 屏幕上的点（0...1）落在桌面哪里。
    func tablePoint(_ n: SIMD2<Float>, aspect: Float) -> SIMD3<Float>? {
        let f = tan(camera.camera.fieldOfViewInDegrees * .pi / 360)
        let d = camera.orientation.act([(n.x * 2 - 1) * f * aspect, (1 - n.y * 2) * f, -1])
        guard d.y < -0.05 else { return nil }
        let t = (Dim.tableY + Dim.tileD - camera.position.y) / d.y
        return camera.position + d * t
    }
    func rub(_ n: SIMD2<Float>, aspect: Float) {
        guard washing, let p = tablePoint(n, aspect: aspect) else { return }
        washTouch = simd_clamp(p, [-0.36, 0, -0.30], [0.36, 2, 0.37])
        washTouchAt = animator.time
    }
}
