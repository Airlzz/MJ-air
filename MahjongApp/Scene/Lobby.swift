import RealityKit
import UIKit
import MahjongCore

/// 主页是一间摄影棚：纯色背景，背景前立着大字，人挡在字前面。
/// 换封面 = 镜头在棚里转到另一位面前，背景跟着变色。中、發、白三色给三位牌友，筒子蓝给自己（个人主页）。
struct Cover {
    let seat: Int
    let wall: UIColor
    let type: UIColor
    /// 墙色是浅的，界面用深色字。
    let light: Bool

    static let all: [Cover] = [
        Cover(seat: 0, wall: UIColor(red: 0.125, green: 0.275, blue: 0.780, alpha: 1), type: UIColor(red: 1.0, green: 0.78, blue: 0.86, alpha: 1), light: false),
        Cover(seat: 1, wall: UIColor(red: 0.035, green: 0.455, blue: 0.330, alpha: 1), type: UIColor(red: 0.80, green: 0.95, blue: 0.62, alpha: 1), light: false),
        Cover(seat: 2, wall: UIColor(red: 0.890, green: 0.180, blue: 0.150, alpha: 1), type: UIColor(red: 1.0, green: 0.93, blue: 0.88, alpha: 1), light: false),
        Cover(seat: 3, wall: UIColor(red: 0.905, green: 0.910, blue: 0.895, alpha: 1), type: UIColor(red: 0.890, green: 0.180, blue: 0.150, alpha: 1), light: true),
    ]
}

extension TableScene {
    private static let hideSigns = ProcessInfo.processInfo.environment["MJ_NOSIGN"] != nil      // 拍头像用
    static let coverFov: Float = 36
    private static let signZ: Float = 1.70

    /// 镜头坐在这位的斜对面；人在画面左边，右边留给界面。
    func coverCamera(_ seat: Int, _ t: Float = 0) -> Transform {
        let q = Self.seatRotation(seat), top = Dim.tableY
        let sway = sin(t * 0.23) * 0.018, bob = sin(t * 0.17) * 0.006
        return Self.look(from: q.act([0.10 + sway, top + 0.50 + bob, -0.78]) , at: q.act([(seat == humanSeat ? -0.45 : -0.19) + sway * 0.4, top + 0.315, 0.66]))
    }

    /// 看镜头。粉发那位的眼珠是画死在贴图上的，朝她自己左边斜，所以让头多转一点，眼神才正好落在镜头上。
    private func gazePoint(_ seat: Int) -> SIMD3<Float> {
        coverCamera(seat).translation + (seat == humanSeat ? Self.seatRotation(seat).act([0.75, 0, 0]) : .zero)
    }

    func startLobby() async {
        showcaseOn = true
        for s in 0..<4 { settle(s) }
        seats = Array(repeating: SeatModel(), count: 4)
        discardPlacement = [:]; horses = []; horseHits = []; selected = nil; raised = []
        setTurn(nil)
        setHomeMode()
        await buildStudio()
        setStudio(true)
        for c in characters { c.setGrip(0, 0); c.setGrip(1, 0) }
        for s in 0..<characters.count { for side in 0..<2 { relax(s, side: side) } }
        setWinds(dealer: 0)
        var all = RuleSet.sichuan.tileSet.makeTiles()
        await prepareTiles(all)
        guard showcaseOn else { return }
        all.shuffle()
        buildWall(tiles: all, dealer: 0, dice: [3, 4])
        for s in 0..<4 {
            let h: [Tile] = Array(all[(s * 13)..<(s * 13 + 13)])
            seats[s].hand = h.sortedForHand()
        }
        for t in all.dropFirst(52) { if let e = entities[t.id], let tr = wallTransforms[t.id] { e.transform = tr } }
        for s in 0..<4 { for (id, tr) in targets(for: s) { entities[id]?.transform = tr } }
        showCover(cover, animated: false)
        lobbyTicket += 1
        let ticket = lobbyTicket
        var nextLook = animator.time + 4
        animator.every { [weak self] now in
            guard let self, self.showcaseOn, ticket == self.lobbyTicket else { return false }
            if let d = Self.debugCamera { self.camera.transform = d.0; self.camera.camera.fieldOfViewInDegrees = d.1; return true }
            if now > self.coverSettled { self.camera.transform = self.coverCamera(self.cover, Float(now - self.coverSettled)) }
            if now > nextLook, self.characters.count == 4 {              // 大部分时间看着镜头，偶尔低头理一眼牌
                let me = self.characters[self.cover]
                let looking = me.lookTarget != nil
                me.lookTarget = looking ? nil : self.gazePoint(self.cover)
                nextLook = now + (looking ? Double.random(in: 0.9...1.6) : Double.random(in: 5...9))
                if !looking { me.setMood(0.6, seconds: 2.5) }
            }
            return true
        }
    }

    /// 换封面。
    func showCover(_ seat: Int, animated: Bool = true) {
        guard characters.count == 4, showcaseOn else { return }
        let old = cover
        characters[old].lookTarget = nil
        cover = seat
        let goal = coverCamera(seat), from = backdropColor, to = Cover.all[seat].wall
        // 镜头对面那位的脑袋正好在机位上，所以棚里只留封面这一位
        for (i, c) in characters.enumerated() { c.body.isEnabled = i == (animated ? old : seat) }
        for (i, e) in signs { e.isEnabled = !Self.hideSigns && (i == seat || (animated && i == old)) }
        if animated {
            let t0 = animator.time, d = 0.95
            coverSettled = t0 + d
            animator.launch(camera, to: goal, duration: d, ease: .easeInOut)
            animator.every { [weak self] now in
                guard let self, self.showcaseOn, self.cover == seat else { return false }
                let k = min(1, (now - t0) / d)
                self.setBackdrop(Self.mix(from, to, smoothstep(0.2, 0.8, k)))
                if old != seat { self.signs[old]?.components.set(OpacityComponent(opacity: Float(1 - smoothstep(0.1, 0.42, k)))) }
                self.signs[seat]?.components.set(OpacityComponent(opacity: Float(smoothstep(0.45, 0.9, k))))
                if k > 0.42, !self.characters[seat].body.isEnabled {          // 转到一半、两边都不在画面里时换人
                    self.characters[old].body.isEnabled = false
                    self.signs[old]?.isEnabled = false
                    self.characters[seat].body.isEnabled = true
                }
                return k < 1
            }
        } else {
            coverSettled = animator.time
            camera.transform = goal
            camera.camera.fieldOfViewInDegrees = fitted(Self.coverFov)
            setBackdrop(to)
            signs[seat]?.components.set(OpacityComponent(opacity: 1))
        }
        characters[seat].lookTarget = gazePoint(seat)
        characters[seat].setMood(0.8, seconds: 3)
    }

    /// 入座：收起摄影棚，换回棋牌室。外面有一层同色的幕布挡着，看不到切换。
    func leaveLobby() {
        showcaseOn = false
        for c in characters { c.setInterest(nil); c.lookTarget = nil }
        setStudio(false)
    }

    private func setStudio(_ on: Bool) {
        studio.isEnabled = on
        for c in room?.root.children.map({ $0 }) ?? [] where c.name == RoomBuilder.shellName { c.isEnabled = !on }
        func props(_ e: Entity) {        // 小几上的茶杯、保温杯：房间收起来以后会悬空
            if ["black", "blue", "glass", "leaf", "porc", "steel", "tea"].contains(where: { e.name == "rt__\($0)" }) { e.isEnabled = !on }
            e.children.forEach(props)
        }
        room.map { props($0.root) }
        if on, characters.count == 4 { characters[humanSeat].setFirstPerson(false) }
        if !on { for c in characters { c.body.isEnabled = true } }
    }

    private func buildStudio() async {
        guard studio.parent == nil else { return }
        root.addChild(studio)
        let ball = ModelEntity(mesh: .generateSphere(radius: 6))
        ball.position.y = Dim.tableY
        backdrop = ball
        studio.addChild(ball)
        setBackdrop(Cover.all[cover].wall)
        let title = await Self.stencil("cover_title")
        for c in Cover.all {
            let side = Entity()
            side.transform.rotation = Self.seatRotation(c.seat)
            let sign = ModelEntity()
            sign.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0])
            if c.seat != humanSeat, let title {
                Self.paint(sign, title, color: c.type, height: 1.16)
                sign.position = [-0.075, Dim.tableY + 0.36, Self.signZ]
            }
            signs[c.seat] = sign
            side.addChild(sign)
            studio.addChild(side)
        }
        await setNameplate(Pref.nickname)
    }

    private func setBackdrop(_ c: UIColor) {
        backdropColor = c
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: c)
        m.faceCulling = .none
        backdrop?.model?.materials = [m]
    }
    private static func mix(_ a: UIColor, _ b: UIColor, _ k: Double) -> UIColor {
        let x = a.cgColor.components ?? [0, 0, 0, 1], y = b.cgColor.components ?? [0, 0, 0, 1]
        return UIColor(red: x[0] + (y[0] - x[0]) * k, green: x[1] + (y[1] - x[1]) * k, blue: x[2] + (y[2] - x[2]) * k, alpha: 1)
    }

    /// 个人主页墙上的大字：自己的昵称。
    func setNameplate(_ name: String) async {
        guard let sign = signs[humanSeat] else { return }
        let chars = Array(name)
        let lines = chars.count <= 2 ? [name] : [String(chars.prefix((chars.count + 1) / 2)), String(chars.dropFirst((chars.count + 1) / 2))]
        let font = UIFont.systemFont(ofSize: 300, weight: .black)
        let sizes = lines.map { ($0 as NSString).size(withAttributes: [.font: font]) }
        let w = max(200, sizes.map(\.width).max() ?? 200) + 40, lh: CGFloat = 310
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: w, height: lh * CGFloat(lines.count) + 40), format: f).image { _ in
            for (i, l) in lines.enumerated() {
                (l as NSString).draw(at: CGPoint(x: 20, y: CGFloat(i) * lh + 20 - (font.lineHeight - lh) / 2),
                                     withAttributes: [.font: font, .foregroundColor: UIColor.white, .strokeColor: UIColor.white, .strokeWidth: -5])
            }
        }
        guard let cg = img.cgImage, let tex = try? await TextureResource(image: cg, options: .init(semantic: .color)) else { return }
        let aspect = Float(w / img.size.height)
        let h = min(lines.count == 1 ? 1.0 : 1.20, 1.62 / aspect)
        Self.paint(sign, (tex, aspect), color: Cover.all[humanSeat].type, height: h)
        sign.position = [0.52 - h * aspect / 2, Dim.tableY + 0.42, Self.signZ]
    }

    private static func paint(_ e: ModelEntity, _ t: (TextureResource, Float), color: UIColor, height: Float) {
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: color, texture: .init(t.0))
        m.blending = .transparent(opacity: .init(scale: 1, texture: .init(t.0)))
        e.model = ModelComponent(mesh: .generatePlane(width: height * t.1, height: height), materials: [m])
    }
    private static func stencil(_ name: String) async -> (TextureResource, Float)? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "png") ?? Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "UI"),
              let t = try? await TextureResource(contentsOf: u, options: .init(semantic: .color)) else { return nil }
        return (t, Float(t.width) / Float(t.height))
    }
}

private func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}
