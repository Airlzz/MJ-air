import RealityKit
import UIKit

/// 坐在牌桌前的一个人。
/// 骨骼：骨盆 → 脊柱（可前倾）→ 胸 → 肩 → 上臂 → 前臂 → 手；脖子 → 头。
/// 手的位置由一个看不见的“目标点”决定，每帧用两段骨反向运动学（IK）算出肘和肩的角度，
/// 所以抓牌、出牌时手是真的伸到那张牌上，够不着就探身。
@MainActor
final class Character {
    struct Look {
        var skin: UIColor
        var hair: UIColor
        var top: UIColor
        var trousers: UIColor
        var longHair: Bool
        var build: Float      // 1 = 普通，>1 壮一些
    }

    static let looks: [Look] = [
        // 本家（只看得到手臂）
        Look(skin: UIColor(red: 0.89, green: 0.73, blue: 0.62, alpha: 1), hair: UIColor(white: 0.06, alpha: 1),
             top: UIColor(red: 0.20, green: 0.22, blue: 0.26, alpha: 1), trousers: UIColor(white: 0.12, alpha: 1), longHair: false, build: 1),
        // 王叔：花白头发，深色夹克
        Look(skin: UIColor(red: 0.82, green: 0.64, blue: 0.52, alpha: 1), hair: UIColor(white: 0.62, alpha: 1),
             top: UIColor(red: 0.18, green: 0.20, blue: 0.16, alpha: 1), trousers: UIColor(red: 0.16, green: 0.14, blue: 0.12, alpha: 1), longHair: false, build: 1.08),
        // 李姐：披肩长发，酒红上衣
        Look(skin: UIColor(red: 0.93, green: 0.78, blue: 0.68, alpha: 1), hair: UIColor(red: 0.10, green: 0.06, blue: 0.05, alpha: 1),
             top: UIColor(red: 0.55, green: 0.10, blue: 0.16, alpha: 1), trousers: UIColor(white: 0.1, alpha: 1), longHair: true, build: 0.9),
        // 阿强：短发，藏青卫衣
        Look(skin: UIColor(red: 0.86, green: 0.69, blue: 0.56, alpha: 1), hair: UIColor(white: 0.04, alpha: 1),
             top: UIColor(red: 0.12, green: 0.20, blue: 0.38, alpha: 1), trousers: UIColor(red: 0.20, green: 0.22, blue: 0.28, alpha: 1), longHair: false, build: 1.0),
    ]

    let seat: Int
    let root = Entity()
    private let spine = Entity()
    private let chest = Entity()
    private let neck = Entity()
    let head = Entity()
    private var shoulders: [Entity] = []
    private var upper: [Entity] = []
    private var fore: [Entity] = []
    private var hands: [Entity] = []
    /// 两只手的目标点（世界坐标，0 = 左手，1 = 右手）。用 Animator 移动它们，手就跟着走。
    let effectors = [Entity(), Entity()]
    var lookTarget: SIMD3<Float>?

    private let upperLen: Float = 0.29
    private let foreLen: Float = 0.27
    private let palm: Float = 0.05
    private var lean: Float = 0.12
    private var breathe: Float = 0
    private let seatRot: simd_quatf

    init(seat: Int, look: Look, firstPerson: Bool, parent: Entity) {
        self.seat = seat
        seatRot = simd_quatf(angle: Float(seat) * .pi / 2, axis: [0, 1, 0])
        root.orientation = seatRot
        parent.addChild(root)
        for e in effectors { parent.addChild(e) }
        build(look, firstPerson: firstPerson)
        for side in 0..<2 { effectors[side].position = restPoint(side) }
    }

    // MARK: 外观

    private func mat(_ c: UIColor, rough: Float, sheen: Bool = false) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: c)
        m.roughness = .init(floatLiteral: rough)
        m.metallic = .init(floatLiteral: 0)
        if sheen { m.sheen = .init(tint: c.withAlphaComponent(1)) }
        return m
    }

    private func part(_ mesh: MeshResource, _ m: some Material, at p: SIMD3<Float>, scale: SIMD3<Float> = [1, 1, 1]) -> ModelEntity {
        let e = ModelEntity(mesh: mesh, materials: [m])
        e.position = p
        e.scale = scale
        return e
    }

    private func build(_ look: Look, firstPerson: Bool) {
        let skin = mat(look.skin, rough: 0.55)
        let cloth = mat(look.top, rough: 0.9, sheen: true)
        let pants = mat(look.trousers, rough: 0.85, sheen: true)
        let hairM = mat(look.hair, rough: 0.5)
        let b = look.build

        // 骨盆在椅子上
        let pelvis = Entity()
        pelvis.position = [0, 0.52, 0.80]
        root.addChild(pelvis)
        pelvis.addChild(part(.generateBox(width: 0.34 * b, height: 0.14, depth: 0.24, cornerRadius: 0.06), pants, at: [0, 0.02, 0]))
        // 大腿伸向桌下，小腿垂下
        for x in [-0.1, 0.1] as [Float] {
            pelvis.addChild(part(.generateBox(width: 0.14 * b, height: 0.13, depth: 0.42, cornerRadius: 0.06), pants, at: [x, 0.0, -0.19]))
            pelvis.addChild(part(.generateBox(width: 0.11 * b, height: 0.44, depth: 0.12, cornerRadius: 0.05), pants, at: [x, -0.24, -0.38]))
            pelvis.addChild(part(.generateBox(width: 0.10, height: 0.07, depth: 0.25, cornerRadius: 0.03),
                                 mat(UIColor(white: 0.08, alpha: 1), rough: 0.35), at: [x, -0.47, -0.43]))
        }

        spine.position = [0, 0.03, 0.02]
        pelvis.addChild(spine)
        spine.addChild(chest)
        // 躯干：腰 + 胸（略宽）
        chest.addChild(part(.generateBox(width: 0.32 * b, height: 0.26, depth: 0.20, cornerRadius: 0.08), cloth, at: [0, 0.14, 0]))
        chest.addChild(part(.generateBox(width: 0.40 * b, height: 0.24, depth: 0.23, cornerRadius: 0.09), cloth, at: [0, 0.34, 0]))
        // 衣领
        chest.addChild(part(.generateBox(width: 0.16, height: 0.04, depth: 0.13, cornerRadius: 0.02), cloth, at: [0, 0.47, 0]))

        neck.position = [0, 0.48, 0]
        chest.addChild(neck)
        neck.addChild(part(.generateCylinder(height: 0.09, radius: 0.048), skin, at: [0, 0.03, 0]))
        head.position = [0, 0.15, -0.01]
        neck.addChild(head)
        buildHead(look, skin: skin, hair: hairM)

        for side in 0..<2 {
            let sx: Float = side == 0 ? -1 : 1
            let sh = Entity()
            sh.position = [sx * 0.205 * b, 0.43, 0]
            chest.addChild(sh)
            sh.addChild(part(.generateSphere(radius: 0.062 * b), cloth, at: .zero))
            let up = Entity()
            sh.addChild(up)
            up.addChild(part(.generateBox(width: 0.10 * b, height: upperLen + 0.02, depth: 0.10 * b, cornerRadius: 0.048 * b), cloth, at: [0, -upperLen / 2, 0]))
            let fo = Entity()
            fo.position = [0, -upperLen, 0]
            up.addChild(fo)
            fo.addChild(part(.generateSphere(radius: 0.047 * b), cloth, at: .zero))
            // 袖子到前臂一半，后半截露手腕
            fo.addChild(part(.generateBox(width: 0.088 * b, height: foreLen * 0.6, depth: 0.088 * b, cornerRadius: 0.042 * b), cloth, at: [0, -foreLen * 0.3, 0]))
            fo.addChild(part(.generateBox(width: 0.066, height: foreLen * 0.5, depth: 0.060, cornerRadius: 0.028), skin, at: [0, -foreLen * 0.72, 0]))
            let hd = Entity()
            hd.position = [0, -foreLen, 0]
            fo.addChild(hd)
            buildHand(hd, skin: skin, side: sx)
            shoulders.append(sh); upper.append(up); fore.append(fo); hands.append(hd)
        }

        hideable = chest.children.filter { c in !shoulders.contains(where: { $0 === c }) }
            + shoulders.compactMap { $0.children.first } + upper.compactMap { $0.children.first }
        setFirstPerson(firstPerson)
    }

    private var hideable: [Entity] = []

    /// 第一人称时，镜头就在这个人眼睛的位置：只保留前臂和手，躯干和头藏起来免得挡镜头。
    func setFirstPerson(_ on: Bool) {
        for e in hideable { e.isEnabled = !on }
    }

    private func buildHead(_ look: Look, skin: PhysicallyBasedMaterial, hair: PhysicallyBasedMaterial) {
        // 头型（前方是 -z）
        head.addChild(part(.generateSphere(radius: 0.1), skin, at: [0, 0.01, 0], scale: [0.86, 1.08, 0.98]))
        head.addChild(part(.generateSphere(radius: 0.07), skin, at: [0, -0.05, -0.02], scale: [0.95, 0.8, 1.0]))  // 下巴
        // 眼睛
        let white = mat(UIColor(white: 0.95, alpha: 1), rough: 0.2)
        let iris = mat(UIColor(red: 0.12, green: 0.08, blue: 0.05, alpha: 1), rough: 0.1)
        let brow = mat(look.hair.withAlphaComponent(1), rough: 0.6)
        for x in [-0.032, 0.032] as [Float] {
            head.addChild(part(.generateSphere(radius: 0.014), white, at: [x, 0.02, -0.083], scale: [1.2, 0.75, 0.6]))
            head.addChild(part(.generateSphere(radius: 0.0075), iris, at: [x, 0.02, -0.0915]))
            head.addChild(part(.generateBox(width: 0.034, height: 0.006, depth: 0.01, cornerRadius: 0.003), brow, at: [x, 0.046, -0.088]))
            head.addChild(part(.generateSphere(radius: 0.024), skin, at: [x * 2.75, 0.005, 0.0], scale: [0.4, 1.0, 0.75]))  // 耳朵
        }
        head.addChild(part(.generateSphere(radius: 0.016), skin, at: [0, -0.008, -0.097], scale: [0.8, 1.2, 1.0]))     // 鼻子
        head.addChild(part(.generateBox(width: 0.036, height: 0.008, depth: 0.01, cornerRadius: 0.004),
                           mat(UIColor(red: 0.62, green: 0.33, blue: 0.32, alpha: 1), rough: 0.4), at: [0, -0.045, -0.086]))  // 嘴
        // 头发
        head.addChild(part(.generateSphere(radius: 0.103), hair, at: [0, 0.042, 0.014], scale: [0.9, 0.85, 1.02]))
        if look.longHair {
            head.addChild(part(.generateBox(width: 0.19, height: 0.30, depth: 0.08, cornerRadius: 0.04), hair, at: [0, -0.08, 0.07]))
            for x in [-0.085, 0.085] as [Float] {
                head.addChild(part(.generateBox(width: 0.04, height: 0.2, depth: 0.09, cornerRadius: 0.02), hair, at: [x, -0.04, 0.02]))
            }
        }
    }

    private func buildHand(_ hd: Entity, skin: PhysicallyBasedMaterial, side: Float) {
        hd.addChild(part(.generateBox(width: 0.075, height: 0.085, depth: 0.026, cornerRadius: 0.012), skin, at: [0, -0.04, 0]))
        // 四指微弯
        for i in 0..<4 {
            let x = -0.027 + Float(i) * 0.018
            let f = part(.generateBox(width: 0.016, height: 0.055, depth: 0.017, cornerRadius: 0.008), skin, at: [x, -0.1, 0.006])
            f.orientation = simd_quatf(angle: 0.35, axis: [1, 0, 0])
            hd.addChild(f)
        }
        let thumb = part(.generateBox(width: 0.018, height: 0.05, depth: 0.018, cornerRadius: 0.009), skin, at: [-side * 0.045, -0.035, -0.01])
        thumb.orientation = simd_quatf(angle: side * 0.6, axis: [0, 0, 1])
        hd.addChild(thumb)
    }

    // MARK: 坐标

    func world(_ local: SIMD3<Float>) -> SIMD3<Float> { seatRot.act(local) }

    /// 手自然搭在桌边。
    func restPoint(_ side: Int) -> SIMD3<Float> {
        world([side == 0 ? -0.16 : 0.16, Dim.tableY + 0.045, 0.47])
    }

    // MARK: 每帧

    func update(dt: Float) {
        breathe += dt
        // 根据手要去的地方决定前倾多少
        var need: Float = 0
        let shoulderRest = world([0, 1.0, 0.74])
        for e in effectors {
            let t = e.position(relativeTo: nil)
            let d = simd_length(SIMD2(t.x - shoulderRest.x, t.z - shoulderRest.z))
            need = max(need, d)
        }
        let target = max(0.10, min(0.62, (need - 0.38) * 1.25))
        lean += (target - lean) * min(1, dt * 5)
        spine.orientation = simd_quatf(angle: -lean, axis: [1, 0, 0])
        chest.scale = [1, 1 + sin(breathe * 1.6) * 0.008, 1 + sin(breathe * 1.6) * 0.012]

        for side in 0..<2 { solveArm(side) }

        // 头：看向正在操作的那只手，没事就看桌面
        let headPos = head.position(relativeTo: nil)
        let focus = lookTarget ?? world([0, Dim.tableY, 0.15])
        let dir = simd_normalize(focus - headPos)
        let want = Self.lookRotation(dir)
        let cur = head.orientation(relativeTo: nil)
        head.setOrientation(simd_slerp(cur, want, min(1, dt * 4)), relativeTo: nil)
    }

    /// 两段骨 IK：肩→肘→手腕，肘尖朝外下方。
    private func solveArm(_ side: Int) {
        let S = shoulders[side].position(relativeTo: nil)
        let T = effectors[side].position(relativeTo: nil)
        let a = upperLen, b = foreLen + palm
        var d = simd_length(T - S)
        let u = d > 1e-4 ? (T - S) / d : SIMD3<Float>(0, -1, 0)
        d = max(abs(a - b) + 0.01, min(a + b - 0.005, d))
        let cosA = max(-1, min(1, (a * a + d * d - b * b) / (2 * a * d)))
        let sinA = sqrt(max(0, 1 - cosA * cosA))
        let sx: Float = side == 0 ? -1 : 1
        let pole = world([sx * 1.0, -0.25, 0.55])
        var p = pole - simd_dot(pole, u) * u
        if simd_length(p) < 1e-4 { p = world([sx, 0, 0]) }
        p = simd_normalize(p)
        let E = S + u * (a * cosA) + p * (a * sinA)
        let down = SIMD3<Float>(0, -1, 0)
        let q1 = Self.rotation(from: down, to: simd_normalize(E - S))
        let reach = S + u * d
        let q2 = Self.rotation(from: down, to: simd_normalize(reach - E))
        upper[side].setOrientation(q1, relativeTo: nil)
        fore[side].setOrientation(q2, relativeTo: nil)
        // 手掌朝下、手指朝前，像要按住一张牌（指尖方向跟随前臂的水平方向）
        var fwd = reach - E
        fwd.y = 0
        if simd_length(fwd) < 1e-3 { fwd = world([0, 0, -1]) }
        let fingers = simd_normalize(simd_normalize(fwd) + SIMD3<Float>(0, -0.45, 0))
        let qh = Self.rotation(from: down, to: fingers)
        // 让手背朝上：绕手指方向转，使手掌法线（本地 +z）朝下
        let palmNormal = qh.act([0, 0, 1])
        let wantNormal = simd_normalize(SIMD3<Float>(0, -1, 0) - simd_dot(SIMD3<Float>(0, -1, 0), fingers) * fingers)
        let twist = atan2(simd_dot(simd_cross(palmNormal, wantNormal), fingers), simd_dot(palmNormal, wantNormal))
        hands[side].setOrientation(simd_quatf(angle: twist, axis: fingers) * qh, relativeTo: nil)
    }

    static func rotation(from a: SIMD3<Float>, to b: SIMD3<Float>) -> simd_quatf {
        let d = simd_dot(a, b)
        if d > 0.99995 {                                 // 很小的角也要转，不然慢动作会一格一格地跳
            let v = simd_cross(a, b)
            return simd_normalize(simd_quatf(ix: v.x / 2, iy: v.y / 2, iz: v.z / 2, r: 1))
        }
        if d < -0.9999 { return simd_quatf(angle: .pi, axis: [1, 0, 0]) }
        return simd_quatf(from: a, to: b)
    }

    static func lookRotation(_ forward: SIMD3<Float>) -> simd_quatf {
        let z = -forward
        let x = simd_normalize(simd_cross([0, 1, 0], z))
        let y = simd_cross(z, x)
        return simd_quatf(simd_float3x3(x, y, z))
    }
}
