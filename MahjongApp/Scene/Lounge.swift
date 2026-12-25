import RealityKit
import UIKit
import SwiftUI

/// 主页：四个人在牌桌旁边的休息区喝茶聊天；开局时放下杯子，起身，绕过家具走到牌桌，拉开椅子坐下。
/// 一整段都是同一个场景里连着演的，没有切换画面。
@MainActor
final class Lounge {
    /// 休息区里的一个位置。
    private struct Perch {
        var ground: SIMD3<Float>          // 髋部下方
        var yaw: Float
        var hip: Float
        var lean: Float
        var cup: SIMD3<Float>             // 茶杯平时搁哪
        var side: Int                     // 用哪只手端
        var chair: String?                // 坐的是能挪的椅子
        var push: Float = 0               // 起身时把椅子往后推多少
    }
    private final class Guest {
        var pose = BodyPose()
        var perch: Perch
        let cup: Entity
        /// 去牌桌这一路的动作，一段接一段：每段先布置，再逐帧推进，返回 false 表示做完了。
        /// 故意不写成 async：帧驱动的好处是随时能停、能跳过，不留半截的任务。
        var stages: [() -> (Float) -> Bool] = []
        var drive: ((Float) -> Bool)?
        /// 手里端着的东西。
        var held: (entity: Entity, side: Int, tilt: Float, offset: SIMD3<Float>, axis: SIMD3<Float>)?
        /// 手要一直跟着的目标（嘴在动，所以每帧重算）。
        var track = Pair<((Float) -> SIMD3<Float>)?>(nil, nil), trackT = Pair<Float>(0, 0)
        var feet = Pair(SIMD3<Float>(), SIMD3<Float>())
        var tilt: Float = 0
        var busy = false
        var steps = Pair(FootLock(), FootLock())
        init(_ p: Perch, _ c: Entity) { perch = p; cup = c }
    }

    private unowned let scene: TableScene
    private var guests: [Guest] = []
    private var tasks: [Task<Void, Never>] = []
    private let props = Entity()
    private let pot = Entity()
    private let stream: ModelEntity
    private var parts: [String: [RoomBuilder.Part]] { scene.room?.parts ?? [:] }
    private var speaker = 1
    private(set) var leaving = false
    private var over = false

    private static let tableShift = SIMD3<Float>(-0.10, 0, 0.22)
    private static let top: Float = 0.7615
    private static let potHome = SIMD3<Float>(3.34, top, -0.97)
    private static let perches: [Perch] = [
        Perch(ground: [4.72, 0, -0.76], yaw: .pi / 2 + 0.22, hip: 0.560, lean: 0.02, cup: [4.24, top, -0.92], side: 1, chair: "chairR", push: 0.24),     // 我
        Perch(ground: [3.72, 0, -1.80], yaw: .pi, hip: 0.525, lean: -0.05, cup: [3.56, top, -1.05], side: 1),                                            // 王叔
        Perch(ground: [2.94, 0, -1.80], yaw: .pi, hip: 0.525, lean: -0.02, cup: [3.06, top, -1.06], side: 0),                                            // 李姐
        Perch(ground: [2.14, 0, -0.76], yaw: -.pi / 2 - 0.22, hip: 0.560, lean: 0.06, cup: [2.66, top, -0.60], side: 1, chair: "chairL", push: 0.17),    // 阿强
    ]
    /// 各人从起身的地方走到自己椅子旁边。里外两条路，不会撞上，也不穿家具。
    private static let routes: [[SIMD3<Float>]] = [
        [[4.60, 0, -0.10], [3.80, 0, 0.34], [2.40, 0, 0.72], [1.35, 0, 1.12], [0.86, 0, 1.20]],
        [[3.05, 0, -1.33], [2.20, 0, -1.33], [1.50, 0, -1.30], [1.42, 0, -0.66]],
        [[2.20, 0, -1.33], [1.50, 0, -1.30], [1.42, 0, -0.62], [0.86, 0, -0.54], [0.62, 0, -0.78]],
        [[2.36, 0, -0.18], [1.80, 0, 0.55], [1.18, 0, 1.40], [0.55, 0, 1.74], [-0.35, 0, 1.76], [-0.98, 0, 1.40], [-1.14, 0, 0.92]],
    ]
    private static let forced = ProcessInfo.processInfo.environment["MJ_LOUNGE"].flatMap(Int.init)      // 调试：只做这一种小动作
    private static let sideOf: [Float] = [1, 1, -1, 1]          // 从椅子的哪一侧进（座位坐标，+1 = 右）
    private static let delay: [Double] = [1.05, 0.95, 0.20, 0.0]

    init(_ scene: TableScene) {
        self.scene = scene
        var water = UnlitMaterial(color: UIColor(red: 0.78, green: 0.62, blue: 0.30, alpha: 1))
        water.blending = .transparent(opacity: .init(floatLiteral: 0.55))
        stream = ModelEntity(mesh: .generateCylinder(height: 1, radius: 0.0022), materials: [water])
    }

    // MARK: - 布置

    func open() {
        guard scene.characters.count == 4 else { return }
        scene.root.addChild(props)
        arrange()
        let light = Entity()
        light.components.set(SpotLightComponent(color: UIColor(red: 1, green: 0.95, blue: 0.88, alpha: 1), intensity: 7500, innerAngleInDegrees: 38, outerAngleInDegrees: 74, attenuationRadius: 7))
        light.look(at: [3.45, 0.6, -1.1], from: [3.1, 2.62, 0.7], relativeTo: nil)
        props.addChild(light)

        for s in 0..<4 {
            let p = Self.perches[s], cup = Self.makeCup()
            cup.position = p.cup
            props.addChild(cup)
            let g = Guest(p, cup), c = scene.characters[s]
            g.pose = sitting(s, p)
            g.feet = g.pose.ankle
            guests.append(g)
            c.body.isEnabled = true
            c.setFirstPerson(false)
            c.setFree(g.pose)
            for side in 0..<2 {
                c.setGrip(side, 0); c.setRaise(side, 0); c.setSip(side, 0); c.setAim(nil, side: side)
                scene.animator.stop(c.effectors[side])
                c.effectors[side].position = lap(s, side)
                c.letGo(side)
            }
            c.lookTarget = head(speaker)
            c.performer?.settle(.chair, fade: 0.01)
        }
        Self.buildPot(pot)
        pot.position = Self.potHome
        props.addChild(pot)
        props.addChild(stream)
        stream.isEnabled = false
        scene.receiveLight(props)
        tasks.append(Task { [weak self] in await self?.converse() })
        for s in 0..<4 { tasks.append(Task { [weak self] in await self?.live(s) }) }
    }

    private func arrange() {
        RoomBuilder.move(parts["teatable"] ?? [], by: Self.tableShift)
        RoomBuilder.move(parts["cups"] ?? [], by: Self.tableShift)
        for q in parts["plant"] ?? [] { q.entity.isEnabled = false }                        // 机位就在这盆绿萝的位置
        for q in parts["fu"] ?? [] { q.entity.isEnabled = false }                           // 主页的按钮浮在这面墙前面，留干净
        for q in parts["pot"] ?? [] { q.entity.isEnabled = false }                          // 换成能拿起来的壶
        // 抱枕挪到沙发右头，左边给人坐
        RoomBuilder.move(parts["pillow0"] ?? [], by: [1.47, 0, -0.01], turn: -0.5, around: [2.93, 0.66, -1.85])
        RoomBuilder.move(parts["pillow1"] ?? [], by: [0.94, 0, 0.0], turn: 0.25, around: [3.33, 0.66, -1.85])
        for s in [0, 3] { moveLoungeChair(s, 0) }
        for s in 0..<4 { moveSeat(s, 0) }
    }
    /// 休息区两把椅子：从原来的位置搬到茶桌两头。
    private func moveLoungeChair(_ s: Int, _ back: Float) {
        let p = Self.perches[s]
        guard let tag = p.chair else { return }
        let from = tag == "chairL" ? SIMD3<Float>(3.12, 0, -0.30) : SIMD3<Float>(3.98, 0, -0.28)
        let now: Float = tag == "chairL" ? 0.10 : -0.12
        let to = p.ground - BodyPose.forward(p.yaw) * (back + 0.02)
        RoomBuilder.move(parts[tag] ?? [], by: to - from, turn: p.yaw - now, around: from)
    }
    /// 牌桌边的椅子（手搓桌是圆凳）往后拉出多少。
    private func moveSeat(_ s: Int, _ back: Float) {
        let d = TableScene.seatRotation(s).act([0, 0, back])
        RoomBuilder.move(parts["s\(s)"] ?? [], by: d)
        RoomBuilder.move(parts["stool-s\(s)"] ?? [], by: d)
    }

    private func sitting(_ s: Int, _ p: Perch) -> BodyPose {
        var b = BodyPose(ground: p.ground, yaw: p.yaw, hip: p.hip, lean: p.lean)
        let h = scene.characters[s].build.ankle, r = BodyPose.right(p.yaw), f = BodyPose.forward(p.yaw)
        let w: Float = s % 2 == 1 ? 0.15 : 0.085                                              // 男的膝盖分开点，女的并拢
        if scene.characters[s].performer != nil { b.mocap = true; b.lean = 0 }
        for i in 0..<2 {
            let x: Float = i == 0 ? -1 : 1
            if b.mocap { b.ankle[i] = p.ground + simd_quatf(angle: p.yaw, axis: [0, 1, 0]).act(scene.characters[s].clipAnkle(i)); b.footYaw[i] = p.yaw; continue }
            b.ankle[i] = p.ground + r * x * w + f * (0.38 + x * 0.03) + [0, h, 0]
            b.footYaw[i] = p.yaw - x * (s % 2 == 1 ? 0.22 : 0.05)
        }
        return b
    }

    // MARK: - 每帧

    /// 在人物摆姿势之前：推进大动作，手跟着嘴、脚慢慢挪。
    func before(_ dt: Float) {
        guard !over else { return }
        for (s, g) in guests.enumerated() {
            let c = scene.characters[s]
            c.performer?.step(dt)
            if leaving {
                if g.drive == nil, !g.stages.isEmpty { g.drive = g.stages.removeFirst()() }
                if let d = g.drive, !d(dt) {
                    g.drive = nil
                    if g.stages.isEmpty { arrived(s) }
                }
            } else if g.pose.mocap {
                plant(s, dt, ground: g.perch.ground, yaw: g.perch.yaw)
            } else {
                for i in 0..<2 {                                   // 换脚的位置：抬一点再放下
                    let d = g.feet[i] - g.pose.ankle[i], far = simd_length(SIMD2(d.x, d.z)), h = c.build.ankle
                    if far > 0.002 { g.pose.ankle[i] += SIMD3(d.x, 0, d.z) * min(1, dt * 5); g.pose.ankle[i].y = h + min(0.02, far * 0.3) }
                }
            }
            if over { return }
            if settled[s] { continue }
            c.setFree(g.pose)
            if facing == s, !leaving { c.lookTarget = eye }
            for i in 0..<2 { if let t = g.track[i] { g.trackT[i] += dt; c.effectors[i].position = t(g.trackT[i]) } }
        }
        shoot(dt)
    }
    /// 按动作数据给脚找落点，踩住就不动。
    private func plant(_ s: Int, _ dt: Float, ground: SIMD3<Float>, yaw: Float) {
        let g = guests[s], c = scene.characters[s]
        guard let p = c.performer?.pose else { return }
        let q = simd_quatf(angle: yaw, axis: [0, 1, 0])
        for i in 0..<2 {
            let a = ground + q.act(c.clipAnkle(i)), was = g.steps[i].locked
            (g.pose.ankle[i], g.pose.footYaw[i]) = g.steps[i].solve(a, yaw, planted: p.plant[i], dt)
            if leaving, g.steps[i].locked, !was, g.steps[i].travelled > 0.12 { SoundEngine.shared.play(.step, volume: 0.10); g.steps[i].travelled = 0 }
        }
    }
    /// 人物摆好之后：手里的杯子贴着指尖。
    func after() {
        guard !over else { return }
        for (s, g) in guests.enumerated() {
            guard let h = g.held, let tip = scene.characters[s].fingertip(h.side) else { continue }
            g.tilt += (h.tilt - g.tilt) * 0.12
            let q = simd_quatf(angle: g.tilt, axis: h.axis)
            h.entity.position = tip + q.act(h.offset)
            h.entity.orientation = q
        }
    }
    private func pause(_ t: Double) async { await scene.animator.wait(t) }
    private var stopped: Bool { leaving || over || Task.isCancelled }

    // MARK: - 闲聊

    private func head(_ s: Int) -> SIMD3<Float> {
        guard s < guests.count else { return [3.4, 1.15, -1.2] }
        return scene.characters[s].mouthPoint + [0, 0.05, 0]
    }
    private func local(_ s: Int, _ v: SIMD3<Float>) -> SIMD3<Float> { scene.characters[s].world(v) }
    /// 手搭在腿上。
    private func lap(_ s: Int, _ side: Int) -> SIMD3<Float> {
        let x: Float = side == 0 ? -1 : 1
        return local(s, [x * Float.random(in: 0.07...0.13), Self.perches[s].hip + 0.085, Float.random(in: 0.46...0.54)])
    }
    private func hand(_ s: Int, _ side: Int, to p: SIMD3<Float>, _ t: Double, arc: Float = 0.02) async {
        await scene.animator.move(scene.characters[s].effectors[side], to: Transform(translation: p), duration: t, arc: arc, ease: .reach)
    }
    private func rest(_ s: Int, _ side: Int, _ t: Double = 0.6) {
        let c = scene.characters[s]
        guests[s].track[side] = nil
        c.setGrip(side, 0); c.setRoll(side, 0.2); c.setSip(side, 0); c.setRaise(side, 0); c.setAim(nil, side: side)
        scene.animator.launch(c.effectors[side], to: Transform(translation: lap(s, side)), duration: t, arc: 0.03, ease: .reach)
        c.letGo(side)
    }

    /// 轮流说话：有人讲，别人看着他、点头，讲完有时一起笑。
    private func converse() async {
        await pause(0.8)
        while !stopped {
            let old = speaker
            speaker = (0..<4).filter { $0 != old && $0 != facing }.randomElement()!
            let long = Double.random(in: 2.2...4.6), me = speaker, c = scene.characters[me]
            let to = (0..<4).filter { $0 != me }.randomElement()!
            for s in 0..<4 where s != me && s != facing && !guests[s].busy { listen(s, me, after: Double.random(in: 0.05...0.5)) }
            c.lookTarget = head(to)
            c.talk(Float(long))
            c.setMood(Float.random(in: 0.1...0.6), seconds: Float(long))
            if !guests[me].busy { tasks.append(Task { [weak self] in await self?.gesture(me, long) }) }
            await pause(long * 0.55)
            if stopped { return }
            c.lookTarget = head((0..<4).filter { $0 != me && $0 != to }.randomElement()!)
            await pause(long * 0.45)
            if stopped { return }
            if Float.random(in: 0...1) < 0.42 { await laugh() }
            await pause(Double.random(in: 0.2...1.1))
            tasks.removeAll { $0.isCancelled }
        }
    }
    private func listen(_ s: Int, _ who: Int, after t: Double) {
        tasks.append(Task { [weak self] in
            await self?.pause(t)
            guard let self, !self.stopped, !self.guests[s].busy else { return }
            let c = self.scene.characters[s]
            c.lookTarget = self.head(who)
            if let p = c.performer, !p.overlaying, Float.random(in: 0...1) < 0.55 {             // 听着，点头应两声
                p.overlay(["gestic_listen_accept_01", "gestic_listen_accept_03", "gestic_listen_neutral_01", "gestic_listen_relaxed_01"].randomElement()!, seconds: .random(in: 2...3.6), fadeIn: 0.5, fadeOut: 0.7, weight: 0.75)
            }
            for _ in 0..<Int.random(in: 0...3) {                                                // 点头
                await self.pause(Double.random(in: 0.4...1.1))
                if self.stopped { return }
                c.setNod(-0.14); await self.pause(0.17); c.setNod(0)
            }
        })
    }
    private func laugh() async {
        for s in 0..<4 where !guests[s].busy && s != facing {
            let c = scene.characters[s]
            c.setMood(1, seconds: Float.random(in: 1.4...2.4))
            c.performer?.overlay(Bool.random() ? "gestic_laugh_low" : "gestic_laugh_loud", from: .random(in: 0.3...1.2), seconds: .random(in: 1.8...3.2), fadeIn: 0.35, fadeOut: 0.8, weight: 0.9)
            c.setPosture(Float.random(in: -0.16 ... -0.06), seconds: 1.2)
            c.talk(Float.random(in: 0.4...0.9))
        }
        for _ in 0..<3 {
            for s in 0..<4 where !guests[s].busy && s != speaker { scene.characters[s].setNod(0.09) }
            await pause(0.14)
            for s in 0..<4 where !guests[s].busy { scene.characters[s].setNod(-0.02) }
            await pause(0.14)
            if stopped { return }
        }
        for s in 0..<4 { scene.characters[s].setNod(0) }
        await pause(0.5)
    }

    /// 说话时手跟着比划：摊手、往前点、一二三数着说。
    private func gesture(_ s: Int, _ seconds: Double) async {
        let g = guests[s], c = scene.characters[s]
        guard !g.busy else { return }
        if let p = c.performer {
            let k = ["gestic_talk_neutral_01", "gestic_talk_neutral_02", "gestic_talk_relaxed_01", "gestic_talk_excited_01"][scene.draw("talk-\(s)", [0, 0, 1, 1, 2, 2, 3])]
            p.overlay(k, from: .random(in: 0.8...16), seconds: Float(seconds) + 0.3, rate: .random(in: 0.92...1.06), fadeIn: 0.5, fadeOut: 0.7)
            c.setPosture(Float.random(in: 0.02...0.08), seconds: Float(seconds))
            return
        }
        g.busy = true
        defer { if !over { g.busy = false } }
        let both = Float.random(in: 0...1) < 0.35, kind = Int.random(in: 0...2)
        let sides = both ? [0, 1] : [Bool.random() ? 0 : 1]
        c.setPosture(0.10, seconds: Float(seconds))
        for i in sides { c.setRoll(i, kind == 0 ? 1 : 0.7); c.setGrip(i, kind == 1 ? 0.28 : 0.05) }
        let end = scene.animator.time + seconds
        var n = 0
        while scene.animator.time < end, !stopped {
            for i in sides {
                let x: Float = i == 0 ? -1 : 1, up: Float = n % 2 == 0 ? 0.045 : -0.035
                let p = local(s, [x * Float.random(in: 0.15...0.27), 0.93 + up + Float.random(in: -0.03...0.03), Float.random(in: 0.38...0.47)])
                scene.animator.launch(c.effectors[i], to: Transform(translation: p), duration: 0.34, arc: 0.012, ease: .easeInOut)
            }
            n += 1
            await pause(Double.random(in: 0.30...0.62))
        }
        guard !stopped else { return }
        for i in sides { rest(s, i) }
        await pause(0.5)
    }

    /// 每个人自己的小动作：喝茶、倒茶、往后靠、换脚、托腮、理头发。
    private func live(_ s: Int) async {
        await pause(Double.random(in: 0.3...1.6) + Double(s) * 0.9)
        while !stopped {
            let g = guests[s], c = scene.characters[s]
            if !g.busy, facing != s {
                let real = c.performer != nil                                // 挠头、摸脸这些小动作由 Performer 自己插
                let kinds = real ? (s == 1 ? [0, 0, 1, 6, 6, 6] : [0, 0, 6, 6, 6]) : s == 1 ? [0, 0, 1, 2, 3, 4] : [0, 0, 0, 2, 3, 4, 5]
                g.busy = true
                switch Self.forced ?? scene.draw("lounge-\(s)", kinds) {
                case 0:
                    if guests.filter({ $0.held != nil }).count >= 2 { await pause(1.5) } else { await drink(s) }          // 别齐刷刷一起举杯
                case 1: await pour(s)
                case 6: await pause(Double.random(in: 1.5...3.5))
                case 2:                                                    // 往后靠，手搭开
                    c.setPosture(-0.20, seconds: Float.random(in: 3...5))
                    c.lookTarget = [Float.random(in: 2.6...4.2), 1.5, 0.6]
                    await pause(1.6)
                case 3:                                                    // 挪挪脚，换个坐姿
                    let f = BodyPose.forward(g.perch.yaw), r = BodyPose.right(g.perch.yaw), base = sitting(s, g.perch).ankle
                    let i = Int.random(in: 0...1)
                    g.feet = base
                    g.feet[i] += f * Float.random(in: -0.12...0.10) + r * Float.random(in: -0.03...0.03)
                    c.setPosture(0.14, seconds: 0.8)
                    await pause(1.0)
                case 4:                                                    // 托腮听着
                    let side = Int.random(in: 0...1)
                    c.setRaise(side, 0.9)
                    await pause(Double.random(in: 1.6...3.0))
                    c.setRaise(side, 0)
                default:                                                   // 看看手表 / 指甲
                    let side = 1 - g.perch.side
                    c.setRoll(side, 0.9)
                    c.lookTarget = local(s, [side == 0 ? -0.10 : 0.10, 0.90, 0.44])
                    await hand(s, side, to: local(s, [side == 0 ? -0.08 : 0.08, 0.86, 0.46]), 0.6, arc: 0.03)
                    await pause(1.1)
                    if !stopped { rest(s, side); c.lookTarget = head(speaker == s ? (s + 1) % 4 : speaker) }
                    await pause(0.5)
                }
                if !over { g.busy = false }
            }
            await pause(Double.random(in: 1.2...4.0))
        }
    }

    /// 端起杯子抿一口，放回去。
    private func drink(_ s: Int) async {
        let g = guests[s], c = scene.characters[s], side = g.perch.side, e = c.effectors[side]
        c.lookTarget = g.perch.cup
        c.setGrip(side, 1)
        c.setRoll(side, 0.5)
        c.setAim(g.perch.cup, side: side)
        await hand(s, side, to: g.perch.cup + [0, 0.052, 0], Double.random(in: 0.65...0.85), arc: 0.05)
        guard !stopped else { return }
        await pause(0.10)
        hold(s, g.cup, side: side)
        c.setAim(nil, side: side)
        c.setSip(side, 1)
        c.lookTarget = head(speaker == s ? (s + 1) % 4 : speaker)
        let a = e.position, up = Float.random(in: 0.85...1.05)
        g.trackT[side] = 0
        g.track[side] = { [weak self] t in
            guard let self else { return a }
            let x = min(1, t / up), k = x * x * x * (10 - 15 * x + 6 * x * x)
            return simd_mix(a, self.lips(s), SIMD3(repeating: k)) + [0, sin(.pi * k) * 0.02, 0]
        }
        await pause(Double(up) + 0.05)
        guard !stopped else { return }
        g.held?.tilt = 0.62
        c.setNod(0.20)
        await pause(Double.random(in: 0.8...1.4))
        guard !stopped else { return }
        g.held?.tilt = 0
        c.setNod(0)
        c.setMood(0.5, seconds: 1.6)
        await pause(0.25)
        if Bool.random() {                                                    // 端着杯子听一会儿
            let b = local(s, [side == 0 ? -0.13 : 0.13, 0.94, 0.46]), from = e.position
            g.trackT[side] = 0
            g.track[side] = { t in simd_mix(from, b, SIMD3(repeating: ease(0, 0.6, t))) }
            c.setSip(side, 0.55)
            await pause(Double.random(in: 1.4...3.2))
            guard !stopped else { return }
        }
        await putDown(s, 0.75)
        guard !stopped else { return }
        rest(s, side)
        await pause(0.4)
    }
    private func lips(_ s: Int) -> SIMD3<Float> {
        let c = scene.characters[s], f = BodyPose.forward(guests[s].pose.yaw)
        return c.mouthPoint + f * 0.020 + [0, 0.006, 0]
    }
    private func hold(_ s: Int, _ e: Entity, side: Int, axis: SIMD3<Float>? = nil, offset: SIMD3<Float> = [0, -0.024, 0]) {
        guests[s].tilt = 0
        guests[s].held = (e, side, 0, offset, axis ?? BodyPose.right(guests[s].pose.yaw))
    }
    /// 把端着的杯子放回桌上。
    private func putDown(_ s: Int, _ t: Double) async {
        let g = guests[s], c = scene.characters[s]
        guard let h = g.held, h.entity === g.cup else { return }
        let side = h.side
        g.track[side] = nil
        g.held?.tilt = 0
        c.setNod(0); c.setSip(side, 0)
        c.setAim(g.perch.cup, side: side)
        if !leaving { c.lookTarget = g.perch.cup }
        await hand(s, side, to: g.perch.cup + [0, 0.052, 0], t, arc: 0.03)
        release(s)
        c.setAim(nil, side: side)
    }
    private func release(_ s: Int) {
        guard let h = guests[s].held else { return }
        guests[s].held = nil
        guests[s].track = Pair(nil, nil)
        let home = h.entity === pot ? Self.potHome : guests[s].perch.cup
        scene.animator.launch(h.entity, to: Transform(translation: home), duration: 0.10)
        SoundEngine.shared.play(.cup, volume: 0.22)
        scene.characters[s].setGrip(h.side, 0)
    }

    /// 王叔提壶，先给李姐添，再给自己添。
    private func pour(_ s: Int) async {
        let g = guests[s], c = scene.characters[s], side = 1, knob = Self.potHome + Self.potGrip
        c.lookTarget = pot.position
        c.setGrip(side, 1); c.setRoll(side, 0.6)
        c.setAim(knob, side: side)
        await hand(s, side, to: knob + [0, 0.022, 0], 0.9, arc: 0.05)
        guard !stopped else { return }
        await pause(0.12)
        hold(s, pot, side: side, axis: [0, 0, 1], offset: -Self.potGrip)
        for who in [2, 1] {
            let cup = guests[who].perch.cup
            guard guests[who].held == nil else { continue }
            let over = cup + [0.108, 0.075, 0] + Self.potGrip
            c.setAim(over, side: side)
            c.lookTarget = cup
            await hand(s, side, to: over + [0, 0.022, 0], 0.75, arc: 0.05)
            guard !stopped else { return }
            g.held?.tilt = 0.62
            await pause(0.42)
            guard !stopped, guests[who].held == nil else { g.held?.tilt = 0; continue }
            let tip = pot.convert(position: Self.potSpout, to: nil), low = cup.y + 0.022, h = max(0.01, tip.y - low)
            stream.scale = [1, h, 1]
            stream.position = [tip.x, low + h / 2, tip.z]
            stream.isEnabled = true
            SoundEngine.shared.play(.pour, volume: 0.16)
            if who == 2, !guests[2].busy { scene.characters[2].lookTarget = cup; scene.characters[2].setNod(-0.12) }
            await pause(1.05)
            stream.isEnabled = false
            if who == 2 { scene.characters[2].setNod(0); scene.characters[2].setMood(0.8, seconds: 1.5) }
            g.held?.tilt = 0
            await pause(0.25)
            guard !stopped else { return }
        }
        c.setAim(knob, side: side)
        c.lookTarget = Self.potHome
        await hand(s, side, to: knob + [0, 0.022, 0], 0.8, arc: 0.04)
        guard !stopped else { return }
        release(s)
        rest(s, side)
        await pause(0.4)
    }

    /// 有人在主页点到他：转过来笑一下。
    func greet(_ s: Int) {
        guard !stopped, s < guests.count else { return }
        let c = scene.characters[s]
        c.lookTarget = scene.camera.position
        c.setMood(1, seconds: 2)
        tasks.append(Task { [weak self] in
            await self?.pause(0.5)
            for _ in 0..<2 { c.setNod(-0.12); await self?.pause(0.16); c.setNod(0); await self?.pause(0.2) }
            await self?.pause(1.4)
            guard let self, !self.stopped else { return }
            c.lookTarget = self.head(self.speaker == s ? (s + 1) % 4 : self.speaker)
        })
    }

    // MARK: - 去牌桌

    /// 四个人起身、走过去、坐下。返回时都已经坐在牌桌边了。
    func depart(speed: Double = 1) async {
        guard !leaving, !over, guests.count == 4 else { return }
        leaving = true
        for t in tasks { t.cancel() }
        tasks = []
        stream.isEnabled = false
        clock = 0
        scene.animator.speed = speed
        let c = scene.characters
        SoundEngine.shared.say("c_hi1", seat: 3, urgent: false)
        c[3].talk(1.4); c[3].setMood(0.9, seconds: 3)
        for s in 0..<4 { c[s].setNod(0); c[s].setRaise(0, 0); c[s].setRaise(1, 0); if s != 3 { c[s].lookTarget = head(3); c[s].setMood(0.7, seconds: 2.5) } }
        for s in 0..<4 { guests[s].stages = script(s) }
        await withCheckedContinuation { onSeated = $0 }
        scene.animator.speed = 1
    }
    private var onSeated: CheckedContinuation<Void, Never>?

    /// 坐定一个；四个都坐定就收场。
    private func arrived(_ s: Int) {
        settled[s] = true
        scene.characters[s].setFree(nil)
        if settled.allSatisfy({ $0 }) { close() }
    }

    private static func seat(_ s: Int, _ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { TableScene.seatRotation(s).act([x, y, z]) }
    private static let slow: [Float] = [1.05, 1.30, 1.05, 0.90]           // 起身、坐下要多久
    private var settled = [false, false, false, false]
    private var stool: Bool { scene.handTable }
    /// 椅子要拉出来多少。
    private var pull: Float { stool ? 0.24 : 0.42 }

    /// 坐下前该站在哪、朝哪：照着“侧身迈进去坐下”那段动作倒推。
    private func entry(_ s: Int) -> (at: SIMD3<Float>, yaw: Float, clip: String) {
        let c = scene.characters[s], side = Self.sideOf[s], turn = Float(s) * .pi / 2, clip = side > 0 ? "sit_down_chair_left" : "sit_down_chair_right"
        let yaw = turn + side * .pi / 2, seat = Self.seat(s, 0, 0, 0.80 + pull)
        guard let a = c.performer?.edge(clip, end: false), let b = c.performer?.edge(clip, end: true) else { return (seat, yaw, clip) }
        let d = (b.pelvis - a.pelvis) * c.motionScale
        return (seat - simd_quatf(angle: yaw, axis: [0, 1, 0]).act([d.x, 0, d.z]), yaw, clip)
    }

    /// 拉椅子时离椅背近一点，坐的时候再往前迈。
    private func aside(_ s: Int) -> SIMD3<Float> { scene.characters[s].performer?.woman == true && !stool ? Self.seat(s, 0, 0, 0.24) : .zero }

    private func script(_ s: Int) -> [() -> (Float) -> Bool] {
        let side = Self.sideOf[s], d = Float(Self.delay[s])
        if scene.characters[s].performer != nil {
            return [
                { [unowned self] in wait(d * 0.6) },
                { [unowned self] in letGo(s) },
                { [unowned self] in wait(d * 0.4) },
                { [unowned self] in rollBack(s) },
                { [unowned self] in getUp(s) },
                { [unowned self] in stroll(s) },
                { [unowned self] in drawChair(s) },
                { [unowned self] in stepIn(s) },
                { [unowned self] in shuffleIn(s) },
            ]
        }
        return [
            { [unowned self] in wait(d * 0.6) },
            { [unowned self] in letGo(s) },
            { [unowned self] in wait(d * 0.4) },
            { [unowned self] in standUp(s) },
            // 走到自己椅子旁边
            { [unowned self] in walk(s, [guests[s].pose.ground] + Self.routes[s] + [Self.seat(s, side * (stool ? 0.46 : 0.55), 0, stool ? 0.86 : 1.04)]) },
            { [unowned self] in pullChair(s) },
            // 侧身迈进去，坐下
            { [unowned self] in walk(s, [guests[s].pose.ground, Self.seat(s, side * 0.34, 0, stool ? 0.74 : 0.85), Self.seat(s, 0, 0, stool ? 0.74 : 0.81)]) },
            { [unowned self] in sitDown(s) },
            { [unowned self] in scootIn(s) },
        ]
    }
    private func wait(_ seconds: Float) -> (Float) -> Bool {
        var left = seconds
        return { dt in left -= dt; return left > 0 }
    }

    /// 手里有东西先放下。
    private func letGo(_ s: Int) -> (Float) -> Bool {
        let g = guests[s], c = scene.characters[s]
        g.track = Pair(nil, nil)
        guard let h = g.held else { return { _ in false } }
        let home = h.entity === pot ? Self.potHome + Self.potGrip + [0, 0.022, 0] : g.perch.cup + [0, 0.052, 0]
        g.held?.tilt = 0
        c.setSip(h.side, 0)
        c.setAim(home, side: h.side)
        scene.animator.launch(c.effectors[h.side], to: Transform(translation: home), duration: 0.55, arc: 0.03, ease: .reach)
        var left: Float = 0.60
        return { [unowned self] dt in
            left -= dt
            if left <= 0 { release(s) }
            return left > 0
        }
    }

    /// 撑着大腿起身，椅子顺势往后蹭。
    private func standUp(_ s: Int) -> (Float) -> Bool {
        let g = guests[s], c = scene.characters[s], p = g.perch
        for i in 0..<2 {
            c.setGrip(i, 0); c.setRoll(i, 0.1); c.setSip(i, 0); c.setAim(nil, side: i)
            scene.animator.launch(c.effectors[i], to: Transform(translation: local(s, [i == 0 ? -0.13 : 0.13, p.hip + 0.095, 0.44])), duration: 0.35, ease: .reach)
        }
        var up = BodyPose(ground: p.ground + BodyPose.forward(p.yaw) * (0.41 - p.push), yaw: p.yaw, hip: c.build.stand)
        up.hang = Pair(1, 1)
        for i in 0..<2 {
            let x: Float = i == 0 ? -1 : 1
            up.ankle[i] = up.ground + BodyPose.right(p.yaw) * x * 0.095 + [0, c.build.ankle, 0]
            up.footYaw[i] = p.yaw - x * 0.12
        }
        c.lookTarget = Self.routes[s][1] + [0, 1.25, 0]
        if p.chair != nil { SoundEngine.shared.play(.chair, volume: 0.20) }
        var m = Settle(from: g.pose, to: up, sitting: false, duration: Self.slow[s])
        return { [unowned self] dt in
            guests[s].pose = m.advance(dt)
            if p.chair != nil { moveLoungeChair(s, p.push * ease(0.05, 0.6, m.t / m.duration)) }
            return !m.done
        }
    }

    /// 手搭上椅背，把椅子拉开。圆凳没有靠背，坐的时候再带出来。
    private func pullChair(_ s: Int) -> (Float) -> Bool {
        let c = scene.characters[s], far = pull
        guard !stool else { moveSeat(s, far); return { _ in false } }
        let near = Self.sideOf[s] > 0 ? 0 : 1, x = Self.sideOf[s] * 0.17, e = c.effectors[near]
        c.lookTarget = Self.seat(s, 0, 0.7, 0.9)
        scene.animator.stop(e)
        e.position = local(s, [near == 0 ? -0.24 : 0.24, 0.85, 0.72])
        c.setGrip(near, 0.25)
        var t: Float = 0
        return { [unowned self] dt in
            t += dt
            let k = ease(0.38, 0.95, t), g = guests[s]
            e.position = simd_mix(e.position, Self.seat(s, x, 1.13, 1.17 + far * k), SIMD3(repeating: min(1, dt * 14)))
            moveSeat(s, far * k)
            g.pose.lean = 0.05 + 0.10 * ease(0, 0.3, t) * (1 - ease(0.8, 1.1, t))
            g.pose.hang[near] = max(1 - ease(0, 0.30, t), ease(0.92, 1.2, t))
            if t > 0.38, t - dt <= 0.38 { SoundEngine.shared.play(.chair, volume: 0.24) }
            if t >= 1.2 { c.setGrip(near, 0) }
            return t < 1.2
        }
    }

    private func sitDown(_ s: Int) -> (Float) -> Bool {
        let g = guests[s], c = scene.characters[s], far = pull
        var down = BodyPose(ground: Self.seat(s, 0, 0, 0.80 + far), yaw: Float(s) * .pi / 2, hip: 0.55, lean: 0.06)
        down.ankle = g.pose.ankle; down.footYaw = g.pose.footYaw
        for i in 0..<2 {                                          // 手去扶扶手，圆凳就撑大腿
            let x: Float = i == 0 ? -1 : 1
            scene.animator.stop(c.effectors[i])
            c.effectors[i].position = stool ? Self.seat(s, x * 0.14, 0.66, 0.50 + far) : Self.seat(s, x * 0.29, 0.715, 0.66 + far)
        }
        c.lookTarget = Self.seat(s, 0, 0.8, 0.1)
        var m = Settle(from: g.pose, to: down, sitting: true, duration: Self.slow[s])
        return { [unowned self] dt in
            guests[s].pose = m.advance(dt)
            return !m.done
        }
    }

    /// 连人带椅往前蹭两下。
    private func scootIn(_ s: Int) -> (Float) -> Bool {
        let g = guests[s], c = scene.characters[s], far = pull, turn = Float(s) * .pi / 2
        let feet = g.pose.ankle, feetYaw = g.pose.footYaw, goal = c.tableAnkles(), p = c.habit.rest[0]
        for i in 0..<2 {
            let to = Self.seat(s, (i == 0 ? -1 : 1) * p.x, Dim.tableY + p.y, p.z)
            scene.animator.launch(c.effectors[i], to: Transform(translation: to), duration: 0.9, arc: 0.06, ease: .reach, delay: 0.35)
        }
        c.lookTarget = nil
        var t: Float = 0
        return { [unowned self] dt in
            t += dt
            let k = 0.55 * ease(0, 0.38, t) + 0.45 * ease(0.50, 0.88, t), g = guests[s]
            g.pose.ground = Self.seat(s, 0, 0, 0.80 + far * (1 - k))
            moveSeat(s, far * (1 - k))
            let first = sin(.pi * min(1, t / 0.40)), second = t > 0.5 ? sin(.pi * min(1, (t - 0.5) / 0.40)) : 0
            g.pose.lean = 0.06 + 0.13 * (first + second)
            for x: Float in [0.05, 0.52] where t > x && t - dt <= x { SoundEngine.shared.play(.chair, volume: 0.13) }
            for i in 0..<2 {
                let w = ease(0.10 + Float(i) * 0.30, 0.50 + Float(i) * 0.30, t)
                g.pose.ankle[i] = simd_mix(feet[i], goal[i], SIMD3(repeating: w)) + [0, sin(.pi * w) * 0.018, 0]
                g.pose.footYaw[i] = turned(feetYaw[i], turn, w)
            }
            return t < 0.95
        }
    }

    // MARK: 真人动作版

    /// 坐着把椅子往后蹭开，给腿腾地方。沙发不用。
    private func rollBack(_ s: Int) -> (Float) -> Bool {
        let g = guests[s], c = scene.characters[s], p = g.perch
        for i in 0..<2 { c.letGo(i) }
        c.performer?.stance = nil
        c.performer?.endOverlay()
        c.lookTarget = Self.routes[s][1] + [0, 1.25, 0]
        guard p.chair != nil else { return { _ in false } }
        SoundEngine.shared.play(.chair, volume: 0.20)
        var t: Float = 0
        return { [unowned self] dt in
            t += dt
            let k = ease(0, 0.62, t), at = p.ground - BodyPose.forward(p.yaw) * p.push * k
            g.pose.ground = at
            g.pose.lean = 0.16 * sin(.pi * min(1, t / 0.62))
            plant(s, dt, ground: at, yaw: p.yaw)
            moveLoungeChair(s, p.push * k)
            return t < 0.62
        }
    }
    private static let tempo: [Float] = [1.02, 0.90, 1.0, 1.12]

    private func getUp(_ s: Int) -> (Float) -> Bool {
        let g = guests[s], c = scene.characters[s], m = c.performer!, k = c.motionScale, from = g.pose.ground, yaw = g.pose.yaw, hip = g.pose.hip
        m.play("sit_stand_up_chair_01", rate: Self.tempo[s] * 1.08, fade: 0.35)
        let p0 = m.edge("sit_stand_up_chair_01", end: false)!.pelvis
        return { [unowned self] dt in
            let p = m.pose.pelvis, x = m.time / m.length
            let d = (p - p0) * k
            g.pose.ground = from + simd_quatf(angle: yaw, axis: [0, 1, 0]).act([d.x, 0, d.z])
            g.pose.hip = p.y * k + (hip - p0.y * k) * (1 - ease(0.12, 0.62, x))
            g.pose.lean *= max(0, 1 - dt * 6)
            plant(s, dt, ground: g.pose.ground, yaw: yaw)
            return x < 0.80                                               // 站直了就走，不等最后那一下立定
        }
    }

    /// 走过去：起步、走几个来回、收步，都是真人的步子；路线多长就把步幅匀一匀。
    private func stroll(_ s: Int) -> (Float) -> Bool {
        let g = guests[s], c = scene.characters[s], m = c.performer!, k = c.motionScale, goal = entry(s)
        let route = Route([g.pose.ground] + Self.routes[s] + [goal.at + aside(s)])
        func span(_ n: String) -> Float { -(m.edge(n, end: true)!.pelvis.z - m.edge(n, end: false)!.pelvis.z) * k }
        let a = span("walk_start"), b = span("walk_neutral"), z = span("walk_stop")
        let n = max(0, Int(((route.length - a - z) / b).rounded())), stretch = route.length / (a + z + b * Float(n))
        // 朝向一路累加，最后一段转到要坐的方向
        var y = g.pose.yaw, list: [Float] = []
        for i in 0...max(1, Int(route.length / 0.05)) { y = turned(y, route.yaw(Float(i) * 0.05), 1); list.append(y) }
        let from = g.pose.yaw, last = turned(y, goal.yaw, 1), rate = Self.tempo[s], stand = g.pose.hip
        var done: Float = 0, part = 0, left = n, yaw = from, clock: Float = 0
        m.play("walk_start", rate: rate, fade: 0.30)
        return { [unowned self] dt in
            clock += dt
            var here = -m.pose.pelvis.z * k
            if m.ended {
                done += part == 0 ? a : part == 1 ? b : z
                let over = max(0, m.time - m.length)                       // 多出来的零头带到下一圈，步子才匀
                if part == 2 { here = 0 } else {
                    if left > 0 { part = 1; left -= 1; m.play("walk_neutral", from: over, rate: rate, fade: 0.10) } else { part = 2; m.play("walk_stop", from: over, rate: rate, fade: 0.10) }
                    here = -m.pose.pelvis.z * k
                }
            }
            let gone = min(route.length, (done + here) * stretch), i = min(Float(list.count - 1), gone / 0.05), lo = Int(i), hi = min(lo + 1, list.count - 1)
            var want = list[lo] + (list[hi] - list[lo]) * (i - Float(lo))
            want = from + (want - from) * ease(0, 0.55, gone)
            want += (last - want) * ease(route.length - 0.75, route.length - 0.05, gone)
            yaw += (want - yaw) * min(1, dt * 9)
            g.pose.ground = route.at(gone) + BodyPose.right(yaw) * m.pose.pelvis.x * k
            g.pose.yaw = yaw
            g.pose.hip = m.pose.pelvis.y * k + (stand - m.edge("walk_start", end: false)!.pelvis.y * k) * (1 - ease(0, 0.5, clock))
            g.pose.lean *= max(0, 1 - dt * 5)
            plant(s, dt, ground: g.pose.ground, yaw: yaw)
            // 边走边看路，快到了看椅子，偶尔瞟一眼旁边的人
            let near = route.length - gone < 1.3, glance = clock > 1.0 && clock < 2.0 && s != 1
            c.lookTarget = near ? Self.seat(s, 0, 0.8, 0.9) : glance ? head((s + 1) % 4) : g.pose.ground + BodyPose.forward(yaw) * 2.4 + [0, 1.25, 0]
            return !(part == 2 && m.time > m.length * 0.80)
        }
    }

    /// 手搭上椅背，身子往后带一下，把椅子拉开。
    private func drawChair(_ s: Int) -> (Float) -> Bool {
        let g = guests[s], c = scene.characters[s], far = pull, goal = entry(s)
        let start = g.pose.ground, yaw0 = g.pose.yaw
        // 面朝椅子侧边，靠椅背那边的手去拉
        let hand = Self.sideOf[s] > 0 ? 0 : 1, e = c.effectors[hand], x = Self.sideOf[s] * 0.19
        c.lookTarget = Self.seat(s, 0, stool ? 0.45 : 1.0, 1.1)
        var t: Float = 0, grabbed = false
        let long: Float = stool ? 0.75 : 1.35
        return { [unowned self] dt in
            t += dt
            let k = ease(0.42, long - 0.28, t)
            if !grabbed { grabbed = true; c.setGrip(hand, 0.26); scene.animator.stop(e) }
            let back = stool ? Self.seat(s, x * 0.8, 0.50, 0.86 + far * k) : Self.seat(s, x, 1.12, 1.17 + far * k)
            if t < long - 0.18 { e.position += (back - e.position) * min(1, dt * (t < 0.42 ? 9 : 16)) } else if t - dt < long - 0.18 { c.setGrip(hand, 0); c.letGo(hand) }
            moveSeat(s, far * k)
            if t > 0.44, t - dt <= 0.44 { SoundEngine.shared.play(.chair, volume: 0.24) }
            // 重心跟着往椅背那边让半步
            let w = ease(0, long, t), sway = Self.seat(s, 0, 0, 1) * 0.07 * sin(.pi * k)
            g.pose.ground = simd_mix(start, goal.at + aside(s), SIMD3(repeating: w)) + sway
            g.pose.yaw = turned(yaw0, goal.yaw, w)
            g.pose.lean = (stool ? 0.42 : 0.16) * ease(0.05, 0.4, t) * (1 - ease(long - 0.4, long, t))
            plant(s, dt, ground: g.pose.ground, yaw: g.pose.yaw)
            return t < long
        }
    }

    /// 侧身迈到椅子前面，转身坐下。
    private func stepIn(_ s: Int) -> (Float) -> Bool {
        let g = guests[s], c = scene.characters[s], m = c.performer!, k = c.motionScale, goal = entry(s)
        let gap = g.pose.ground - goal.at, off = turned(goal.yaw, g.pose.yaw, 1) - goal.yaw, hip0 = g.pose.hip
        let p0 = m.edge(goal.clip, end: false)!.pelvis, p1 = m.edge(goal.clip, end: true)!.pelvis
        let front = Self.seat(s, 0, 0, -1) * (stool || m.woman ? 0.06 : 0.24)                 // 绕开扶手
        m.play(goal.clip, rate: Self.tempo[s] * 1.12, fade: 0.30)
        c.lookTarget = Self.seat(s, 0, 0.75, 0.5)
        return { [unowned self] dt in
            let x = m.time / m.length, d = (m.pose.pelvis - p0) * k
            g.pose.ground = goal.at + simd_quatf(angle: goal.yaw, axis: [0, 1, 0]).act([d.x, 0, d.z]) + gap * (1 - ease(0, 0.4, x)) + front * ease(0.10, 0.36, x) * (1 - ease(0.52, 0.74, x))
            g.pose.yaw = goal.yaw + m.pose.yaw + off * (1 - ease(0, 0.4, x))
            g.pose.hip = m.pose.pelvis.y * k + (hip0 - p0.y * k) * (1 - ease(0, 0.3, x)) + (0.55 - p1.y * k) * ease(0.45, 0.85, x)
            g.pose.lean *= max(0, 1 - dt * 6)
            plant(s, dt, ground: g.pose.ground, yaw: g.pose.yaw)
            if x > 0.62 { c.lookTarget = Self.seat(s, 0, 0.8, 0) }
            return x < 0.93
        }
    }

    /// 坐稳了，双手扶着椅子往前蹭两下，手搭上桌沿。
    private func shuffleIn(_ s: Int) -> (Float) -> Bool {
        let g = guests[s], c = scene.characters[s], far = pull, from = g.pose.ground, to = Self.seat(s, 0, 0, 0.80), yaw0 = g.pose.yaw, yaw = Float(s) * .pi / 2, hip = g.pose.hip
        c.performer?.settle(.table, fade: 0.8)
        c.lookTarget = nil
        var t: Float = 0
        return { [unowned self] dt in
            t += dt
            let k = 0.55 * ease(0.05, 0.45, t) + 0.45 * ease(0.62, 1.0, t)
            g.pose.ground = simd_mix(from, to, SIMD3(repeating: k))
            g.pose.yaw = turned(yaw0, yaw, ease(0, 0.6, t))
            g.pose.hip = hip + (0.55 - hip) * ease(0, 0.5, t)
            moveSeat(s, far * (1 - k))
            let push = sin(.pi * min(1, max(0, (t - 0.05) / 0.42))) + sin(.pi * min(1, max(0, (t - 0.62) / 0.40)))
            g.pose.lean = 0.12 * push
            for x: Float in [0.08, 0.64] where t > x && t - dt <= x { SoundEngine.shared.play(.chair, volume: 0.13) }
            plant(s, dt, ground: g.pose.ground, yaw: g.pose.yaw)
            return t < 1.15
        }
    }

    private func walk(_ s: Int, _ path: [SIMD3<Float>]) -> (Float) -> Bool {
        let g = guests[s], c = scene.characters[s]
        var w = Walk(route: Route(path), from: g.pose.yaw, to: Float(s) * .pi / 2, feet: g.pose.ankle.map { SIMD3<Float>($0.x, 0, $0.z) }, feetYaw: g.pose.footYaw, style: Stride.all[s], build: c.build)
        return { [unowned self] dt in
            let pose = w.advance(dt)
            guests[s].pose = pose
            c.lookTarget = pose.ground + BodyPose.forward(pose.yaw) * 2.2 + [0, 1.18, 0]        // 眼睛看着前面
            if w.tapped { SoundEngine.shared.play(.step, volume: 0.10) }
            return !w.done
        }
    }

    /// 不看了，直接坐好。
    func skip() { if leaving, !over { close() } }

    /// 收场：四个人都在牌桌边坐好，休息区恢复原样。
    func close() {
        guard !over else { return }
        over = true
        leaving = true
        for t in tasks { t.cancel() }
        tasks = []
        for (s, g) in guests.enumerated() {
            let c = scene.characters[s]
            g.drive = nil; g.stages = []; g.held = nil; g.track = Pair(nil, nil)
            for i in 0..<2 { c.setGrip(i, 0); c.setRaise(i, 0); c.setSip(i, 0); c.setAim(nil, side: i) }
            c.setNod(0)
            c.performer?.settle(.table, fade: 0.3)
            for i in 0..<2 { c.letGo(i) }
            c.setFree(nil)
            if !settled[s] { for i in 0..<2 { scene.animator.stop(c.effectors[i]); c.effectors[i].position = c.restPoint(i) } }
            c.lookTarget = nil
            moveSeat(s, 0)
        }
        for s in [0, 3] { moveLoungeChair(s, settled[s] ? Self.perches[s].push : 0) }
        props.removeFromParent()
        for q in (parts["plant"] ?? []) + (parts["fu"] ?? []) { q.entity.isEnabled = true }
        for c in scene.characters { c.body.isEnabled = true }
        if scene.lounge === self { scene.lounge = nil }
        let f = onSeated; onSeated = nil
        f?.resume()
    }

    // MARK: - 镜头

    /// 主页平时的机位：四个人在画面左边，右边留给界面。
    static let wide = (eye: SIMD3<Float>(4.66, 1.46, 1.95), at: SIMD3<Float>(4.40, 0.93, -1.2), fov: Float(48))
    /// 单独看某个人。
    static func portrait(_ s: Int, close: Bool = false, height: Float? = nil) -> (eye: SIMD3<Float>, at: SIMD3<Float>, fov: Float) {
        let p = perches[s], f = BodyPose.forward(p.yaw), r = BodyPose.right(p.yaw), eyes = SIMD3<Float>(p.ground.x, height ?? p.hip + 0.58, p.ground.z)
        let k: Float = close ? 0.62 : 1
        let e = eyes + f * 1.35 * k + r * (s == 3 ? 0.35 : -0.35) * (close ? 0.25 : 1) + SIMD3<Float>(0, close ? 0.06 : 0.10, 0)
        let view = simd_normalize(eyes - e), right = simd_normalize(simd_cross(view, [0, 1, 0]))
        return (e, eyes + right * 0.42 * (close ? 0.60 : 1) - SIMD3<Float>(0, close ? 0.0 : 0.10, 0), 40)
    }
    /// 还没点“开始”：四个人在正中间，画面上什么都没有。
    static let front = (eye: SIMD3<Float>(3.62, 1.40, 2.20), at: SIMD3<Float>(3.42, 1.10, -1.2), fov: Float(47))
    var focus: Int? { didSet { scene.signs[0]?.isEnabled = focus == 0 } }          // nil = 看全景；自己的名字只在个人主页亮出来
    var attract = false
    /// 换装时：镜头凑近脸，人看着镜头。
    var near = false
    var facing: Int? { didSet {
        guard let s = facing, s != oldValue, s < guests.count, !leaving, !over else { return }
        let g = guests[s]                                  // 手放下来，别挡着脸
        if g.held?.entity === g.cup { g.held = nil; g.cup.position = g.perch.cup; g.cup.orientation = simd_quatf(angle: 0, axis: [0, 1, 0]) }
        for i in 0..<2 where g.held == nil { rest(s, i, 0.4) }
    } }
    /// 这个座位换了个人：手放回腿上，脚按新的身高摆。
    func replaced(_ s: Int) {
        guard s < guests.count, !leaving, !over else { return }
        let g = guests[s], c = scene.characters[s]
        if g.held != nil { g.held = nil; g.cup.position = g.perch.cup; g.cup.orientation = simd_quatf(angle: 0, axis: [0, 1, 0]) }
        g.pose = sitting(s, g.perch); g.feet = g.pose.ankle
        c.setFirstPerson(false); c.setFree(g.pose)
        g.track[0] = nil; g.track[1] = nil
        c.performer?.settle(.chair, fade: 0.01)
        g.steps = Pair(FootLock(), FootLock())
        for i in 0..<2 { c.effectors[i].position = lap(s, i); c.letGo(i) }
    }
    /// 开场幕布拉开时，镜头从远处慢慢推进来。
    func pushIn() { eye = [2.35, 1.95, 2.35]; at = [3.0, 0.95, -1.0]; eyeV = .zero; atV = .zero; scene.camera.camera.fieldOfViewInDegrees = scene.fitted(60); slowly = 3.2 }
    private var slowly: Float = 0
    var onBeat: ((IntroBeat) -> Void)?
    private var beat: IntroBeat?
    private static let title: Float = 1.7, each: Float = 1.75, sweep: Float = 4.6
    private static let order = [3, 2, 1]              // 谁先起身先拍谁
    private var eye = wide.eye, at = wide.at, eyeV = SIMD3<Float>(), atV = SIMD3<Float>(), clock: Float = 0
    private var drift: Float = 0

    func cut() { let g = shot(); eye = g.eye; at = g.at; eyeV = .zero; atV = .zero; scene.camera.camera.fieldOfViewInDegrees = scene.fitted(g.fov) }
    private func shot() -> (eye: SIMD3<Float>, at: SIMD3<Float>, fov: Float) {
        guard leaving else {
            let narrow = scene.view.map { $0.bounds.width < $0.bounds.height * 1.7 } ?? false
            if let f = focus {
                var p = Self.portrait(f, close: near, height: near ? scene.characters[f].mouthPoint.y + 0.085 : nil)
                let v = simd_normalize(p.at - p.eye), right = simd_normalize(simd_cross(v, [0, 1, 0]))
                if near, let b = scene.view?.bounds.size, b.height > 1 {
                    // 换装面板 440 宽、贴在右边：按这块屏幕算出剩下多少，让脸落在空白处正中间
                    let free = Float(max(0.2, 1 - 470 * FitScale<EmptyView>.factor(b) / b.width)), half = tan(scene.fitted(p.fov) * .pi / 360) * Float(b.width / b.height)
                    let head = scene.characters[f].mouthPoint, eyes = SIMD3<Float>(head.x, p.at.y, head.z)          // 跟着真实的头，她歪一歪身子也不会出画
                    let side = simd_normalize(simd_cross(eyes - p.eye, [0, 1, 0]))          // 横移要垂直于看她的方向，不然她一歪，方屏幕上就偏
                    p.at = eyes + side * (1 - free * 1.08) * half * simd_length(eyes - p.eye)
                } else if narrow { p.at += right * 0.05 }
                return p
            }
            var w = attract ? Self.front : Self.wide
            if narrow { w.fov += 6 }         // iPad、折叠屏：两边的人别被裁掉
            return w
        }
        switch beat {
        case .title, nil: return ([3.75, 1.30, 1.75], [3.15, 1.02, -0.9], 46)
        case .foe(let s): return hero(s)
        case .table:
            if settled[0] { break }
            // 绕着牌桌转半圈，一边转一边往下贴，最后停在“我”身后
            let k = ease(0, Self.sweep, clock - Self.title - Self.each * 3), a = 0.10 + k * 1.30, d = 2.35 - k * 0.65
            return ([cos(a) * d, (stool ? 1.35 : 1.62) + sin(.pi * min(1, k * 1.05)) * 0.55 + k * (stool ? 0.10 : 0.34), sin(a) * d], [0, 0.80 - k * 0.04, 0], 50)
        }
        if settled[0] { return ([0.10, stool ? 1.80 : 1.98, 1.55], [0, 0.76, -0.05], 60) }          // 跟到“我”身后，接着就是第一人称
        return ([1.75, 1.98, 1.98], [0.02, 0.70, -0.12], 56)
    }
    /// 给敌人的正脸特写：镜头压低一点，跟着他走，人在画面右边，左边留给名字。
    private func hero(_ s: Int) -> (eye: SIMD3<Float>, at: SIMD3<Float>, fov: Float) {
        let g = guests[s].pose, m = scene.characters[s].mouthPoint, f = BodyPose.forward(g.yaw), r = BodyPose.right(g.yaw)
        let e = m + f * 1.55 + r * 0.45 + SIMD3<Float>(0, -0.16, 0)
        let view = simd_normalize(m - e), right = simd_normalize(simd_cross(view, [0, 1, 0]))
        return (e, m - right * 0.36 - SIMD3<Float>(0, 0.10, 0), 40)
    }
    /// 换到下一段字幕；换段就是剪一刀。
    private func edit() {
        let k = Int((clock - Self.title) / Self.each), now: IntroBeat = clock < Self.title ? .title : k < Self.order.count ? .foe(Self.order[k]) : .table
        guard now != beat else { return }
        beat = now
        // 特写里别让走在前头的人挡住镜头；反正是剪辑点，看不出来
        for (s, c) in scene.characters.enumerated() {
            if case .foe(let who) = now, s != who {
                let d = scene.characters[s].mouthPoint - scene.characters[who].mouthPoint
                c.body.isEnabled = simd_dot(d, BodyPose.forward(guests[who].pose.yaw)) < -0.7
            } else { c.body.isEnabled = true }
        }
        if now != .title {
            let g = shot()
            eye = g.eye; at = g.at; eyeV = .zero; atV = .zero
            scene.camera.camera.fieldOfViewInDegrees = scene.fitted(g.fov)
        }
        onBeat?(now)
    }
    private func shoot(_ dt: Float) {
        if let d = TableScene.debugCamera { scene.camera.transform = d.0; scene.camera.camera.fieldOfViewInDegrees = d.1; return }
        if leaving { clock += dt; edit() }
        drift += dt
        var g = shot()
        scene.fovGoal = g.fov
        if !leaving { g.eye += [sin(drift * 0.21) * 0.045, sin(drift * 0.16) * 0.018, 0] }
        var w: Float = leaving ? 1.7 : 3.4
        if case .foe = beat { w = 9 }                      // 贴着人走
        if beat == .table, !settled[0] { w = 7 }
        if slowly > 0, !leaving { slowly -= dt; w = 1.25 }
        let h = min(dt, 0.05)
        eyeV += ((g.eye - eye) * (w * w) - eyeV * (2 * w)) * h; eye += eyeV * h
        atV += ((g.at - at) * (w * w) - atV * (2 * w)) * h; at += atV * h
        scene.camera.transform = TableScene.look(from: eye, at: at)
    }

    // MARK: - 茶具

    /// 车削出来的器皿：prof = (半径, 高度)，从底往上。
    static func lathe(_ prof: [SIMD2<Float>], seg: Int = 28) -> MeshResource? {
        var p: [SIMD3<Float>] = [], n: [SIMD3<Float>] = [], idx: [UInt32] = []
        for (k, q) in prof.enumerated() {
            let a = prof[max(0, k - 1)], b = prof[min(prof.count - 1, k + 1)], d = b - a, m = simd_length(d) > 1e-6 ? simd_normalize(SIMD2(d.y, -d.x)) : SIMD2(1, 0)
            for i in 0...seg {
                let t = Float(i) / Float(seg) * 2 * .pi
                p.append([q.x * cos(t), q.y, q.x * sin(t)]); n.append([m.x * cos(t), m.y, m.x * sin(t)])
            }
        }
        let w = UInt32(seg + 1)
        for k in 0..<UInt32(prof.count - 1) { for i in 0..<UInt32(seg) { let a = k * w + i, b = a + w; idx += [a, b, a + 1, a + 1, b, b + 1] } }
        var d = MeshDescriptor()
        d.positions = .init(p); d.normals = .init(n); d.primitives = .triangles(idx)
        return try? .generate(from: [d])
    }
    /// 杯子、壶只做一次，以后都是复制：每次回主页重做一遍要停顿几十毫秒。
    private static let cupModel = turnCup(), potModel: Entity = { let e = Entity(); shapePot(e); return e }()
    static func makeCup() -> Entity { cupModel.clone(recursive: true) }
    private static func buildPot(_ e: Entity) { for c in potModel.children { e.addChild(c.clone(recursive: true)) } }
    private static func turnCup() -> Entity {
        let e = Entity()
        guard let body = lathe([[0, 0.004], [0.0105, 0.004], [0.0115, 0], [0.0135, 0.001], [0.0140, 0.005], [0.0170, 0.018], [0.0205, 0.034], [0.0232, 0.046], [0.0222, 0.0465], [0.0192, 0.034], [0.0155, 0.018], [0.0110, 0.0075], [0, 0.0065]]),
              let ring = lathe([[0.02125, 0.0372], [0.02180, 0.0396]]) else { return e }
        var porc = RoomBuilder.pbr(UIColor(red: 0.94, green: 0.94, blue: 0.92, alpha: 1), roughness: 0.16, clearcoat: 1)
        porc.faceCulling = .none
        let cup = ModelEntity(mesh: body, materials: [porc])
        cup.components.set(GroundingShadowComponent(castsShadow: true))
        e.addChild(cup)
        e.addChild(ModelEntity(mesh: ring, materials: [RoomBuilder.pbr(UIColor(red: 0.12, green: 0.24, blue: 0.52, alpha: 1), roughness: 0.2, clearcoat: 1)]))
        let tea = ModelEntity(mesh: .generateCylinder(height: 0.001, radius: 0.0190), materials: [RoomBuilder.pbr(UIColor(red: 0.55, green: 0.27, blue: 0.06, alpha: 1), roughness: 0.04)])
        tea.position.y = 0.0335
        e.addChild(tea)
        return e
    }
    /// 壶把的上端：手捏在这里。
    private static let potGrip = SIMD3<Float>(0.066, 0.066, 0), potSpout = SIMD3<Float>(-0.092, 0.068, 0)
    private static func shapePot(_ e: Entity) {
        let clay = RoomBuilder.pbr(UIColor(red: 0.36, green: 0.17, blue: 0.10, alpha: 1), roughness: 0.42)
        func add(_ m: MeshResource?, _ p: SIMD3<Float> = .zero, _ q: simd_quatf = simd_quatf(angle: 0, axis: [0, 1, 0])) {
            guard let m else { return }
            let x = ModelEntity(mesh: m, materials: [clay])
            x.position = p; x.orientation = q
            x.components.set(GroundingShadowComponent(castsShadow: true))
            e.addChild(x)
        }
        add(lathe([[0, 0.002], [0.026, 0.002], [0.028, 0], [0.030, 0.002], [0.043, 0.018], [0.0475, 0.034], [0.044, 0.052], [0.031, 0.064], [0.029, 0.066], [0.0285, 0.068], [0.024, 0.0725], [0.010, 0.076], [0.005, 0.078], [0.0065, 0.083], [0.0085, 0.087], [0.006, 0.091], [0, 0.092]]))
        for (a, b, r) in [(SIMD3<Float>(-0.040, 0.026, 0), SIMD3<Float>(-0.068, 0.046, 0), Float(0.0095)), ([-0.066, 0.044, 0], [-0.092, 0.069, 0], 0.0062)] {      // 壶嘴
            let d = b - a
            add(.generateCylinder(height: simd_length(d) * 1.12, radius: r), (a + b) / 2, simd_quatf(from: [0, 1, 0], to: simd_normalize(d)))
        }
        let n = 9                                                                                 // 壶把
        for i in 0..<n {
            func at(_ k: Int) -> SIMD3<Float> { let t = (Float(k) / Float(n) - 0.5) * 2.7; return [0.046 + 0.030 * cos(t), 0.038 + 0.026 * sin(t), 0] }
            let a = at(i), b = at(i + 1), d = b - a
            add(.generateCylinder(height: simd_length(d) * 1.25, radius: 0.0042), (a + b) / 2, simd_quatf(from: [0, 1, 0], to: simd_normalize(d)))
        }
    }
}
