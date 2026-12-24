import RealityKit
import UIKit

/// 牌桌四周：每人手边的小圆几和水杯、按座位转房间、360° 自由视角。
extension TableScene {

    // MARK: 坐在哪一方

    /// 每个人眼里自己都坐在下方，所以转的是房间：四个人看到的背景不一样，就像真的坐在桌子四边。
    func turnRoom(_ seat: Int) {
        guard let room else { return }
        roomTurn = ((seat % 4) + 4) % 4
        let q = simd_quatf(angle: -Float(roomTurn) * .pi / 2, axis: [0, 1, 0])
        for c in room.root.children where c.name == RoomBuilder.shellName { c.orientation = q }
        iblSource.orientation = q
    }

    // MARK: 小圆几和水杯

    private static let corner = SIMD3<Float>(1.02, 0, 1.00), saucer = SIMD3<Float>(0.90, 0.642, 0.93)

    /// 房间里原来只有对面两家有小圆几，给另外两家也配上。
    func buildSideTables() {
        guard waterCups.isEmpty, let shell = room?.root.children.first(where: { $0.name == RoomBuilder.shellName }) else { return }
        let gold = RoomBuilder.pbr(UIColor(red: 0.83, green: 0.64, blue: 0.33, alpha: 1), roughness: 0.28, metallic: 1)
        let dark = RoomBuilder.pbr(UIColor(white: 0.05, alpha: 1), roughness: 0.32, clearcoat: 0.4)
        for x: Float in [Self.corner.x, -Self.corner.x] {
            let t = Entity()
            t.name = "extra-table"
            for (y, r) in [(Float(0.640), Float(0.222)), (0.275, 0.205)] {
                let top = ModelEntity(mesh: .generateCylinder(height: 0.010, radius: r - 0.006), materials: [dark])
                top.position.y = y - 0.006
                t.addChild(top)
                if let ring = Lounge.lathe([[r - 0.007, y - 0.014], [r, y - 0.013], [r, y + 0.002], [r - 0.007, y + 0.003]], seg: 40) { t.addChild(ModelEntity(mesh: ring, materials: [gold])) }
            }
            for k in 0..<4 {
                let a = Float(k) * .pi / 2 + 0.5, leg = ModelEntity(mesh: .generateCylinder(height: 0.64, radius: 0.0075), materials: [gold])
                leg.position = [cos(a) * 0.207, 0.32, sin(a) * 0.207]
                t.addChild(leg)
            }
            t.position = [x, 0, Self.corner.z]
            for c in t.children { c.components.set(GroundingShadowComponent(castsShadow: true)) }
            shell.addChild(t)
        }
        for s in 0..<4 {
            let c = Lounge.makeCup()
            c.scale = SIMD3(repeating: 1.45)
            c.position = Self.seatRotation(s).act(Self.saucer)
            root.addChild(c)
            waterCups.append(c)
        }
        receiveLight(shell)
        for c in waterCups { receiveLight(c) }
        showSideTables(false)
    }
    /// 走路入座时要从那儿经过，坐下以后才摆出来。
    func showSideTables(_ on: Bool) {
        for c in waterCups { c.isEnabled = on }
        room?.root.children.filter { $0.name == RoomBuilder.shellName }.forEach { s in s.children.filter { $0.name == "extra-table" }.forEach { $0.isEnabled = on } }
    }

    /// 侧身拿起手边的杯子，喝一口，放回去。
    func drinkWater(_ s: Int) async {
        guard s < characters.count, s < waterCups.count, !drinking.contains(s), !washing, lounge == nil else { return }
        drinking.insert(s)
        defer { drinking.remove(s) }
        settle(s)
        let c = characters[s], cup = waterCups[s], q = Self.seatRotation(s), home = q.act(Self.saucer), first = isFirstPerson(s) && cameraMode.isFirstPerson
        let e = c.effectors[1], axis = q.act([1, 0, 0]), low: Float = -0.030
        lastDrink[s] = animator.time
        c.lookTarget = home + [0, 0.05, 0]
        c.setSide(first ? 0 : 0.42)
        c.setAim(home, side: 1); c.setGrip(1, 1); c.setRoll(1, 0.6)
        await animator.move(e, to: Transform(translation: home + [0, 0.072, 0]), duration: 0.80, arc: 0.05, ease: .reach)
        await animator.wait(0.10)
        guard characters.indices.contains(s), characters[s] === c else { return }
        SoundEngine.shared.play(.cup, seat: s, volume: 0.15)
        // 端起来以后，杯子一直贴着指尖
        var tilt: Float = 0, tiltGoal: Float = 0, holding = true
        animator.every { [weak self] _ in
            guard let self, holding, !self.showcaseOn else { return false }
            tilt += (tiltGoal - tilt) * 0.10
            let r = simd_quatf(angle: tilt, axis: axis), tip = c.fingertip(1) ?? e.position
            cup.position = tip + r.act([0, low, 0]); cup.orientation = r
            return true
        }
        c.setSide(0); c.setAim(nil, side: 1)
        if !first { c.setSip(1, 1) }
        c.lookTarget = nil
        let from = e.position, t0 = animator.time, up = 0.95
        var sipping = true
        animator.every { [weak self] now in
            guard let self, sipping else { return false }
            let x = Float(min(1, (now - t0) / up)), k = x * x * x * (10 - 15 * x + 6 * x * x)
            let lips = first ? self.camera.position + self.camera.orientation.act([0.03, -0.085, -0.20]) : c.mouthPoint + q.act([0, 0.006, -0.020])
            e.position = simd_mix(from, lips, SIMD3(repeating: k)) + [0, sin(.pi * k) * 0.03, 0]
            return true
        }
        await animator.wait(up + 0.08)
        tiltGoal = 0.62; c.setNod(first ? 0 : 0.18)
        await animator.wait(Double.random(in: 1.0...1.5))
        tiltGoal = 0; c.setNod(0)
        await animator.wait(0.30)
        sipping = false
        c.setSip(1, 0); c.setSide(first ? 0 : 0.42); c.setAim(home, side: 1)
        await animator.move(e, to: Transform(translation: home + [0, 0.072, 0]), duration: 0.85, arc: 0.03, ease: .reach)
        holding = false
        animator.launch(cup, to: Transform(scale: cup.scale, rotation: simd_quatf(angle: 0, axis: [0, 1, 0]), translation: home), duration: 0.10)
        SoundEngine.shared.play(.cup, seat: s, volume: 0.22)
        c.setSide(0)
        c.setMood(0.5, seconds: 1.2)
        relax(s)
        await animator.wait(0.3)
    }

    // MARK: 自由视角

    /// 一根手指转，两根手指拉近拉远。镜头出不了房间，也钻不进家具和人里。
    struct FreeCam {
        var yaw: Float = 0.5, pitch: Float = 0.6, far: Float = 1.6          // 手指要去的地方
        var y: Float = 0.5, p: Float = 0.6, d: Float = 1.6                  // 现在在哪（追着上面跑）
        var spin = SIMD2<Float>()                                           // 松手后的惯性
        var held = false
        var eye: SIMD3<Float>?
    }
    static let pivot = SIMD3<Float>(0, Dim.tableY + 0.10, 0)
    /// 房间里能站镜头的范围，和要避开的大件（房间自己的坐标，来自 room.usdc 量出来的包围盒）。
    private static let inside: (lo: SIMD3<Float>, hi: SIMD3<Float>) = ([-2.52, 0.22, -2.16], [5.12, 2.55, 2.16])
    private static let bulky: [(lo: SIMD3<Float>, hi: SIMD3<Float>)] = [
        ([2.45, 0, -2.35], [4.85, 0.98, -1.55]), ([2.55, 0, -1.45], [4.52, 0.86, -0.52]),            // 沙发、茶桌
        ([2.80, 0, -0.60], [3.45, 0.98, 0.02]), ([3.66, 0, -0.60], [4.30, 0.98, 0.04]),              // 两把椅子
        ([-2.75, 0, -2.35], [2.55, 1.60, -1.72]), ([4.42, 0, 1.46], [5.30, 1.56, 2.25]),            // 柜子、绿萝
    ]
    private static let low: [(lo: SIMD3<Float>, hi: SIMD3<Float>)] = [
        ([-1.27, 0, -1.25], [-0.78, 0.92, -0.75]), ([0.78, 0, -1.25], [1.27, 0.92, -0.75]),          // 四张小圆几
        ([-1.27, 0, 0.75], [-0.78, 0.92, 1.25]), ([0.78, 0, 0.75], [1.27, 0.92, 1.25]),
    ]

    func startFree() {
        let v = camera.position - Self.pivot, l = max(0.5, simd_length(v))
        free.y = atan2(v.x, v.z); free.p = asin(max(-1, min(1, v.y / l))); free.d = l
        free.yaw = free.y + 0.5; free.pitch = max(0.62, min(1.0, free.p)); free.far = max(2.1, min(2.5, l * 1.6))      // 退到自己斜后方，看得见自己的牌，整桌人都看得见；太近了旁边的人一俯身就挡满屏
        free.spin = .zero; free.eye = camera.position
        fovGoal = 55
    }
    func dragFree(_ dx: Float, _ dy: Float) {
        free.held = true
        let k: Float = 0.0062
        free.yaw -= dx * k; free.pitch = max(Self.lowest, min(1.50, free.pitch + dy * k * 0.8))
        free.spin = simd_mix(free.spin, [-dx * k, dy * k * 0.8], [0.5, 0.5])
    }
    func dropFree() { free.held = false }
    func zoomFree(_ f: Float) { free.far = max(0.55, min(5.2, free.far / max(0.5, min(2, f)))) }

    /// 朝这个方向最多能退多远：不出墙，不落在家具和人里面。
    private func room(_ yaw: Float, _ pitch: Float, _ far: Float) -> Float {
        let dir = SIMD3<Float>(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
        let q = simd_quatf(angle: -Float(roomTurn) * .pi / 2, axis: [0, 1, 0]).inverse
        let o = q.act(Self.pivot), v = q.act(dir)                // 换到房间自己的坐标里算
        var most = far
        for a in 0..<3 {
            if v[a] > 1e-4 { most = min(most, (Self.inside.hi[a] - o[a]) / v[a]) } else if v[a] < -1e-4 { most = min(most, (Self.inside.lo[a] - o[a]) / v[a]) }
        }
        /// 这条线在盒子里的那一段（进、出）。
        func span(_ lo: SIMD3<Float>, _ hi: SIMD3<Float>, _ o: SIMD3<Float>, _ v: SIMD3<Float>) -> (Float, Float)? {
            var a: Float = -1e9, b: Float = 1e9
            for i in 0..<3 {
                if abs(v[i]) < 1e-5 { if o[i] < lo[i] || o[i] > hi[i] { return nil }; continue }
                let x = (lo[i] - o[i]) / v[i], y = (hi[i] - o[i]) / v[i]
                a = max(a, min(x, y)); b = min(b, max(x, y))
            }
            return a < b && b > 0 ? (max(0, a), b) : nil
        }
        // 屋里的家具：退到它前面为止，不越过去（越过去再绕回来镜头就要大幅伸缩）
        for f in Self.bulky { if let x = span(f.lo - 0.14, f.hi + 0.14, o, v), x.0 > 0.75 { most = min(most, x.0) } }
        // 小圆几、坐着的人和椅背：要么在他前面，要么在他后面，就是不能在他里面
        for f in Self.low { if let x = span(f.lo - 0.10, f.hi + 0.06, o, v), most > x.0, most < x.1 { most = max(0.34, x.0) } }
        for s in 0..<4 {
            let r = Self.seatRotation(s).inverse
            guard let x = span([-0.40, 0, 0.44], [0.40, 1.52, 1.34], r.act(Self.pivot), r.act(dir)), most > x.0, most < x.1 else { continue }
            most = max(0.34, x.0)
        }
        return most
    }

    /// 每帧走一步：先定方向，看看两边一会儿要转到的地方，提前收近，再平滑跟过去。
    func flyFree(_ dt: Float) {
        if !free.held {                                          // 松手后再滑一段
            free.yaw += free.spin.x * min(1, dt * 60); free.pitch = max(Self.lowest, min(1.50, free.pitch + free.spin.y * min(1, dt * 60)))
            free.spin *= exp(-dt * 5.5)
        }
        let k = 1 - exp(-dt * 12)
        free.y += (free.yaw - free.y) * k; free.p += (free.pitch - free.p) * k
        // 左右各看 40 度：越偏的地方影响越小，合起来是一条平滑的边界
        var want = room(free.y, free.p, free.far)
        for a in [Float(0.10), 0.20, 0.32, 0.46, 0.62, 0.80] { for s in [Float(-1), 1] { want = min(want, room(free.y + s * a, free.p, free.far) + a * 2.4) } }
        let gap = want - free.d, step = gap * (1 - exp(-dt * (gap < 0 ? 11 : 4)))
        free.d += max(-7 * dt, min(3 * dt, step))
        let dir = SIMD3<Float>(sin(free.y) * cos(free.p), sin(free.p), cos(free.y) * cos(free.p))
        var at = Self.pivot + dir * free.d
        // 最后一道保险：不管怎样都不出墙
        let turn = simd_quatf(angle: -Float(roomTurn) * .pi / 2, axis: [0, 1, 0])
        at = turn.act(simd_clamp(turn.inverse.act(at), Self.inside.lo - 0.04, Self.inside.hi + 0.04))
        if let e = free.eye { at = e + (at - e) * (1 - exp(-dt * 20)) }
        free.eye = at
        // 退得远了，视线抬一点，多看看房间
        let look = Self.pivot + SIMD3(0, max(0, min(0.35, (free.d - 1.6) * 0.22)), 0)
        camera.transform = Self.look(from: at, at: look)
        // 正好挡在镜头和牌桌中间的人、伸到镜头跟前的手：淡出去，走开了再回来
        let ray = simd_normalize(look - at)
        for (s, c) in characters.enumerated() {
            let to = Self.seatRotation(s).act([0, 1.05, 0.80]) - at, ahead = simd_dot(to, ray), off = simd_length(to - ray * ahead)
            let hand = c.effectors.map { simd_length($0.position - at) }.min() ?? 9
            let goal: Float = (ahead > -0.2 && ahead < 1.05 && off < 0.46) || hand < 0.34 ? 0 : 1
            let now = c.body.isEnabled ? c.body.components[OpacityComponent.self]?.opacity ?? 1 : 0
            let x = now + (goal - now) * min(1, dt * 11)
            if x < 0.03, goal == 0 { c.body.isEnabled = false } else if x > 0.985 { c.body.isEnabled = true; if now < 1 { c.body.components.remove(OpacityComponent.self) } } else { c.body.isEnabled = true; c.body.components.set(OpacityComponent(opacity: x)) }
        }
    }
    /// 最低只到跟桌面差不多平，不钻桌子底下。
    static let lowest: Float = 0.05

    /// 调试 MJ_SPIN=1：自动把自由视角转个遍，记下镜头有没有钻进东西、跑出房间、突然跳一下。
    func patrol(_ dt: Float) {
        patrolT += dt
        let lap = patrolT / 9, k = Int(lap) % 5
        free.held = true
        free.yaw += dt * 2 * .pi / 9
        free.pitch = [0.55, 0.12, 1.2, 0.05, 0.35][k]
        free.far = [1.6, 5.2, 2.6, 5.2, 0.9][k]
        guard let e = free.eye else { return }
        let q = simd_quatf(angle: -Float(roomTurn) * .pi / 2, axis: [0, 1, 0]).inverse, p = q.act(e)
        for (n, b) in Self.bulky.enumerated() where simd_min(p, b.hi - 0.01) == p && simd_max(p, b.lo + 0.01) == p { patrolBad += 1; if patrolBad % 20 == 1 { debugLog("MJ SPIN 钻进第 \(n) 件家具 \(p)") } }
        if p.x < -2.62 || p.x > 5.22 || abs(p.z) > 2.27 || p.y < 0.1 || p.y > 2.75 { patrolBad += 1; if patrolBad % 20 == 1 { debugLog("MJ SPIN 出了房间 \(p)") } }
        for s in 0..<4 { let l = Self.seatRotation(s).inverse.act(e); if abs(l.x) < 0.26, l.z > 0.55, l.z < 1.15, l.y < 1.40 { patrolBad += 1; if patrolBad % 20 == 1 { debugLog("MJ SPIN 钻进人里 \(s) \(l)") } } }
        if let l = patrolLast, patrolStep > 0.004, patrolStep < 0.05 { patrolFast = max(patrolFast, simd_length(e - l) / patrolStep) }      // 这段位移是上一帧走的
        patrolLast = e; patrolStep = dt
        patrolN += 1
        if patrolN % 300 == 0 { debugLog(String(format: "MJ SPIN 走了 %d 帧 不对的 %d 最快 %.1f 米/秒 第 %d 圈", patrolN, patrolBad, patrolFast, Int(lap))); patrolFast = 0 }
    }
    func clearFade() { for c in characters { c.body.components.remove(OpacityComponent.self); c.body.isEnabled = true } }
}
