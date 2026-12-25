import RealityKit
import UIKit

/// 牌桌上一个人需要具备的能力（程序人偶和写实人物都实现它）。
@MainActor
protocol TablePerson: AnyObject {
    var effectors: [Entity] { get }
    var lookTarget: SIMD3<Float>? { get set }
    func world(_ local: SIMD3<Float>) -> SIMD3<Float>
    func restPoint(_ side: Int) -> SIMD3<Float>
    func update(dt: Float)
    func setFirstPerson(_ on: Bool)
    var body: Entity { get }
    /// 真人动作。没有动作数据时是 nil，退回公式算的动作。
    var performer: Performer? { get }
    /// 手闲下来了：慢慢交还给真人动作。
    func letGo(_ side: Int)
    /// 真人动作里脚踝该在哪（身体坐标系，髋下方为原点）。
    func clipAnkle(_ f: Int) -> SIMD3<Float>
    var motionScale: Float { get }
    /// 离开场景。
    func leave()
    /// 手指：0 = 自然搭着，1 = 捏牌。
    func setGrip(_ side: Int, _ amount: Float)
    func talk(_ seconds: Float)
    /// 表情：1 = 笑，-1 = 苦着脸，持续几秒后恢复。
    func setMood(_ value: Float, seconds: Float)
    /// 做一个完整的表情（见 Emote.swift）。
    func play(_ e: Emote, seconds: Float)
    /// 捏脸、平时的表情；换人要重新载入。
    func apply(_ l: Guise)
    func wearFace(_ t: TextureResource?)
    /// 翻腕：0 = 掌心朝下，1 = 手侧立（端详牌、把牌立起来时）。
    func setRoll(_ side: Int, _ amount: Float)
    /// 托腮：手举到脸边，掌心朝自己。
    func setRaise(_ side: Int, _ amount: Float)
    /// 桌上大家在留意的地方（刚打出的牌、正在摸牌的人）。人物自己决定看不看、看多久。
    func setInterest(_ p: SIMD3<Float>?)
    /// 身子往后靠（负）或往前凑（正），过几秒自己恢复。
    func setPosture(_ lean: Float, seconds: Float)
    /// 手接下来要去的地方：身子提前探过去，不然手够不着。
    func setAim(_ p: SIMD3<Float>?, side: Int)
    /// 指尖离它该捏的地方还差多少。
    func reachGap(_ side: Int) -> Float
    var habit: Habit { get }
    /// 离开牌桌时的姿势（喝茶、走路）；nil = 回到牌桌边坐着。
    func setFree(_ p: BodyPose?)
    var build: Build { get }
    /// 坐在牌桌边时两只脚踝在哪（世界坐标）。
    func tableAnkles() -> [SIMD3<Float>]
    /// 嘴和捏着东西的指尖（世界坐标）。
    var mouthPoint: SIMD3<Float> { get }
    func fingertip(_ side: Int) -> SIMD3<Float>?
    /// 端杯子：手从侧前方往嘴边送，掌心朝脸。
    func setSip(_ side: Int, _ amount: Float)
    /// 仰头（正）、低头（负）。
    func setNod(_ amount: Float)
    /// 往右边侧身（弧度）：去够手边小桌上的杯子。
    func setSide(_ amount: Float)
}

/// 每个人打牌的习惯。
struct Habit {
    var tempo: Double = 1            // 动作快慢，大 = 慢
    var slap: Float = 0.3            // 出牌时拍桌子的概率
    var flick: Float = 0.3           // 随手滑出去的概率
    var fidget: Double = 1           // 小动作多少
    var sway: Float = 1              // 身体晃动幅度
    var rest: [SIMD3<Float>] = [[0.17, 0.030, 0.505], [0.11, 0.030, 0.485], [0.23, 0.032, 0.495]]   // 手平时搁在哪（右手；左手镜像）

    static let all: [Habit] = [
        Habit(tempo: 0.95, slap: 0.15, flick: 0.45, fidget: 0.8),
        Habit(tempo: 1.18, slap: 0.12, flick: 0.18, fidget: 0.6, sway: 0.8, rest: [[0.15, 0.030, 0.505], [0.08, 0.034, 0.490], [0.20, 0.030, 0.505]]),
        Habit(tempo: 1.0, slap: 0.08, flick: 0.40, fidget: 1.3, sway: 1.1, rest: [[0.13, 0.030, 0.500], [0.07, 0.034, 0.485], [0.19, 0.030, 0.490]]),
        Habit(tempo: 0.86, slap: 0.60, flick: 0.22, fidget: 1.1, sway: 1.35, rest: [[0.20, 0.030, 0.500], [0.26, 0.034, 0.480], [0.14, 0.030, 0.505]]),
    ]
}

extension Character: TablePerson {
    var body: Entity { root }
    var performer: Performer? { nil }
    func letGo(_ side: Int) {}
    func clipAnkle(_ f: Int) -> SIMD3<Float> { [f == 0 ? -0.1 : 0.1, 0.08, 0] }
    var motionScale: Float { 1 }
    func leave() { root.removeFromParent(); for e in effectors { e.removeFromParent() } }
    func setGrip(_ side: Int, _ amount: Float) {}
    func talk(_ seconds: Float) {}
    func setMood(_ value: Float, seconds: Float) {}
    func play(_ e: Emote, seconds: Float) {}
    func apply(_ l: Guise) {}
    func wearFace(_ t: TextureResource?) {}
    func setRoll(_ side: Int, _ amount: Float) {}
    func setRaise(_ side: Int, _ amount: Float) {}
    func setInterest(_ p: SIMD3<Float>?) {}
    func setPosture(_ lean: Float, seconds: Float) {}
    func setAim(_ p: SIMD3<Float>?, side: Int) {}
    func reachGap(_ side: Int) -> Float { 0 }
    func setFree(_ p: BodyPose?) {}
    var build: Build { Build() }
    func tableAnkles() -> [SIMD3<Float>] { [world([-0.12, 0.08, 0.38]), world([0.12, 0.08, 0.38])] }
    var mouthPoint: SIMD3<Float> { world([0, 1.1, 0.66]) }
    func fingertip(_ side: Int) -> SIMD3<Float>? { nil }
    func setSip(_ side: Int, _ amount: Float) {}
    func setNod(_ amount: Float) {}
    func setSide(_ amount: Float) {}
    var habit: Habit { Habit() }
}

/// 写实人物。模型是站立 T 字姿势，带 3ds Max Biped 骨骼。这里每帧改写关节：
/// 坐姿（大腿前伸、小腿下垂）、上身前倾、两段骨 IK 让手落到目标点、头转向关注点。
@MainActor
final class RealCharacter: TablePerson {
    let seat: Int
    let root = Entity()           // 座位坐标系（座位在 +z，面向桌心）
    private let holder = Entity() // 把模型的轴向、单位、位置对齐到座位
    let effectors = [Entity(), Entity()]
    var lookTarget: SIMD3<Float>?

    private var masks: [String: TextureResource] = [:]      // 头发、眉毛、睫毛的透明贴图
    private var skinned: [ModelEntity] = []
    private var model: ModelEntity!
    private var names: [String] = []
    private var parent: [Int] = []
    private var bind: [Transform] = []
    private var local: [Transform] = []
    private var remap: [[Int]] = []   // 每个蒙皮网格的关节顺序 → 主骨架索引

    private struct Joints {
        var pelvis = -1, spine = -1, spine1 = -1, spine2 = -1, neck = -1, head = -1
        var upper = [-1, -1], fore = [-1, -1], hand = [-1, -1], finger = [-1, -1]
        var thigh = [-1, -1], calf = [-1, -1], foot = [-1, -1]
    }
    private var j = Joints()
    private var lean: Float = 0.1
    var stooping: Float { lean }
    private static let logReach = ProcessInfo.processInfo.environment["MJ_REACH"] != nil      // 调试：手没跟上牌时打印差距
    private var aims: [SIMD3<Float>?] = Array(repeating: nil, count: 2)
    private var rise: Float = 0, riseVel: Float = 0, stretch: [Float] = [1, 1]
    private var gaps: [Float] = [0, 0]
    func setAim(_ p: SIMD3<Float>?, side: Int) { aims[side] = p; if p != nil { engage(side) } }
    func reachGap(_ side: Int) -> Float { gaps[side] }
    private var headTurn = simd_quatf(angle: 0, axis: [0, 1, 0])
    private var firstPerson = false
    private var breathe: Float = 0
    private let seatRot: simd_quatf
    /// 身体坐标系现在在哪。坐在牌桌边时就是座位；喝茶、走路时跟着人走。
    private var frameRot: simd_quatf, framePos = SIMD3<Float>()
    private var free: BodyPose?
    private(set) var build = Build()
    private var footBind: [simd_quatf] = [simd_quatf(angle: 0, axis: [0, 1, 0]), simd_quatf(angle: 0, axis: [0, 1, 0])]     // 站直时脚的朝向（身体坐标系）
    private var mouthLocal: SIMD3<Float>?                       // 嘴在头关节里的位置
    private var sip: [Float] = [0, 0], sipGoal: [Float] = [0, 0], nod: Float = 0, nodGoal: Float = 0, hang: [Float] = [0, 0]
    private func toLocal(_ p: SIMD3<Float>) -> SIMD3<Float> { frameRot.inverse.act(p - framePos) }
    private static let pelvisHome = SIMD3<Float>(0, 0.55, 0.80)
    var body: Entity { root }

    // 手指与表情：轴和位移都在绑定姿势下算好，存成“父关节坐标系”里的常量
    private struct Finger { var joint: Int; var axis: SIMD3<Float>; var rest: Float; var grip: Float; var thumb = false; var across: SIMD3<Float>? = nil }
    private struct FacePart { var joint: Int; var up: SIMD3<Float>; var out: SIMD3<Float> }   // 各 = 一个眼裂高度
    private var fingers: [[Finger]] = [[], []]
    private var face: [String: FacePart] = [:]
    private var palmLocal: [SIMD3<Float>?] = Array(repeating: nil, count: 2)      // 掌心朝向（手关节坐标系）
    /// 由表情形变换算来的平移骨：权重 1 时要移动的位移（已在父关节坐标系里）。
    private var morphs: [String: (joint: Int, offset: SIMD3<Float>)] = [:]
    private var lids: [String: (Int, SIMD3<Float>)] = [:]
    private var lidClose: Float = 0.42      // 合眼要转的角度，因模型而异
    private var gaze: Float = 0.03          // 眼珠略往下看牌
    private var jawAxis = SIMD3<Float>(1, 0, 0)
    private var grip: [Float] = [0, 0], gripGoal: [Float] = [0, 0]
    private var blinkIn: Float = Float.random(in: 0.5...4), blinkT: Float = -1
    private var talkLeft: Float = 0, mouth: Float = 0
    private var moodGoal: Float = 0, moodLeft: Float = 0, mood: Float = 0
    // 整套表情形变（Rocketbox 的人物才有）
    private var shapes: [(entity: ModelEntity, names: [[String]])] = []
    private var weights: [String: Float] = [:]                  // 现在脸上的样子，朝目标慢慢变
    private var sculpt: [String: Float] = [:]
    private var emote: Emote?, emoteLeft: Float = 0, emoteT: Float = 0, emoteOn: Float = 0
    private var resting: Emote?
    private var ownFace: [(ModelEntity, Int, MaterialParameters.Texture?)] = []      // 脸那块材质和它原来的贴图

    func leave() { root.removeFromParent(); for e in effectors { e.removeFromParent() } }
    static func load(seat: Int, look: Guise, parent: Entity) async -> RealCharacter? {
        let c = await load(seat: seat, resource: look.persona.file, parent: parent)
        c?.apply(look)
        c?.hire(woman: look.persona.woman)
        return c
    }
    static func load(seat: Int, resource: String, parent: Entity) async -> RealCharacter? {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "usdz", subdirectory: "Characters")
                ?? Bundle.main.url(forResource: resource, withExtension: "usdz") else { return nil }
        let t0 = CFAbsoluteTimeGetCurrent()
        guard let loaded = try? await Entity(contentsOf: url) else { return nil }
        let t1 = CFAbsoluteTimeGetCurrent()
        let c = RealCharacter(seat: seat)
        if let a = ["seat3_beard": Float(0.50), "seat0_pink": 0.88, "seat2_yuki": 0.69][resource] { c.lidClose = a }
        for k in ["hair", "brow", "lash", "glas", "bear"] + ["face", "body", "skin", "suit", "shoe", "gfac", "gbac"].map({ $0 + "_mask" }) {
            let n = resource + "_" + k, ext = k.hasSuffix("_mask") ? "jpg" : "png"
            if let u = Bundle.main.url(forResource: n, withExtension: ext) ?? Bundle.main.url(forResource: n, withExtension: ext, subdirectory: "Characters") {
                c.masks[k] = try? await TextureResource(contentsOf: u, options: .init(semantic: .raw))
            }
        }
        let t2 = CFAbsoluteTimeGetCurrent()
        guard c.attach(loaded) else { return nil }
        parent.addChild(c.root)
        for e in c.effectors { parent.addChild(e) }
        for side in 0..<2 { c.effectors[side].position = c.restPoint(side) }
        // 着色器头一次要编译几秒，不干等：先用普通材质出场，编译好了再换上
        if looks == nil { Task { [weak c] in await prepareLooks(); c?.upgrade() } }
        debugLog(String(format: "MJ 载入 %@ 模型 %.2f 遮罩 %.2f 上身 %.2f 秒", resource, t1 - t0, t2 - t1, CFAbsoluteTimeGetCurrent() - t2))
        return c
    }

    private init(seat: Int) {
        self.seat = seat
        seatRot = simd_quatf(angle: Float(seat) * .pi / 2, axis: [0, 1, 0])
        frameRot = seatRot
        root.orientation = seatRot
        root.addChild(holder)
    }

    // MARK: 装载与对齐

    private static func key(_ path: String) -> String {
        let last = path.split(separator: "/").last.map(String.init) ?? path
        return last.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private func attach(_ loaded: Entity) -> Bool {
        holder.addChild(loaded)
        func collect(_ e: Entity) {
            if let m = e as? ModelEntity, !m.jointNames.isEmpty { skinned.append(m) }
            for c in e.children { collect(c) }
        }
        collect(loaded)
        guard let main = skinned.max(by: { $0.jointNames.count < $1.jointNames.count }) else { return false }
        model = main
        names = main.jointNames
        bind = main.jointTransforms
        local = bind
        parent = names.map { n in
            let p = n.split(separator: "/").dropLast().joined(separator: "/")
            return names.firstIndex(of: p) ?? -1
        }
        setupFingersAndFace(find: { k in self.names.map(Self.key).firstIndex(of: k) ?? -1 })
        remap = skinned.map { m in m.jointNames.map { names.firstIndex(of: $0) ?? -1 } }

        let keys = names.map(Self.key)
        func find(_ k: String) -> Int { keys.firstIndex(of: k) ?? -1 }
        j.pelvis = find("bip01pelvis"); j.spine = find("bip01spine"); j.spine1 = find("bip01spine1")
        j.spine2 = find("bip01spine2"); j.neck = find("bip01neck"); j.head = find("bip01head")
        for (i, s) in ["l", "r"].enumerated() {
            j.upper[i] = find("bip01\(s)upperarm"); j.fore[i] = find("bip01\(s)forearm")
            j.hand[i] = find("bip01\(s)hand"); j.finger[i] = find("bip01\(s)finger2")
            j.thigh[i] = find("bip01\(s)thigh"); j.calf[i] = find("bip01\(s)calf"); j.foot[i] = find("bip01\(s)foot")
        }
        let need = [j.pelvis, j.spine, j.head, j.upper[0], j.upper[1], j.fore[0], j.fore[1], j.hand[0], j.hand[1],
                    j.thigh[0], j.thigh[1], j.calf[0], j.calf[1]]
        guard need.allSatisfy({ $0 >= 0 }) else {
            print("骨骼名不匹配：\(keys.prefix(12))")
            return false
        }

        // 站立绑定姿势下，在 holder 空间里量出上、右方向和身高，算出对齐用的旋转和缩放
        let M = modelMatrices()
        func hp(_ i: Int) -> SIMD3<Float> { model.convert(position: pos(M[i]), to: holder) }
        let up = simd_normalize(hp(j.head) - hp(j.pelvis))
        var right = hp(j.upper[1]) - hp(j.upper[0])
        right = simd_normalize(right - simd_dot(right, up) * up)
        let fwd = simd_cross(right, up)
        let S = simd_float3x3(right, up, fwd)
        let q = simd_quatf(S.transpose)
        let torso = simd_length(hp(j.head) - hp(j.pelvis))
        let scale = 0.62 / max(torso, 1e-4)   // 骨盆到头顶约 62cm
        let loadedT = loaded.transform
        let wrapper = Entity()
        holder.addChild(wrapper)
        loaded.removeFromParent()
        wrapper.addChild(loaded)
        loaded.transform = loadedT
        wrapper.orientation = q
        wrapper.scale = SIMD3(repeating: scale)
        // 骨盆放到椅面上
        let pelvisNow = model.convert(position: pos(M[j.pelvis]), to: holder)
        wrapper.position = Self.pelvisHome - pelvisNow
        for m in skinned {
            guard let mesh = m.model?.mesh else { continue }
            let k = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: mesh)), names = k.weightSet.map(\.weightNames)
            guard names.contains(where: { !$0.isEmpty }) else { continue }
            m.components.set(k)
            shapes.append((m, names))
        }
        refreshFrame()
        measure()
        calibratePinch()
        for m in skinned {
            m.components.set(GroundingShadowComponent(castsShadow: true))
            // 头发用透明裁切（边缘清楚、不会排序闪烁），眉毛睫毛用半透明
            if var mc = m.model {
                mc.materials = mc.materials.enumerated().map { i, mat -> any Material in
                    guard var pbr = mat as? PhysicallyBasedMaterial else { return mat }
                    var part = String((pbr.name ?? "").prefix(4))      // RealityKit 会把各部位并成一个网格，只能按材质名认
                    if part.isEmpty, masks["hair"] != nil { part = "hair" }      // 新人物的头发载入后没有名字，以前漏掉了，发丝没镂空
                    if part == "face" { ownFace.append((m, i, pbr.baseColor.texture)) }
                    pbr.metallic = .init(floatLiteral: 0)
                    pbr.specular = .init(floatLiteral: 0.4)
                    if let t = masks[part] {
                        pbr.blending = .transparent(opacity: .init(scale: 1, texture: .init(t)))
                        // 镜片要真的半透明，其余用裁切
                        pbr.opacityThreshold = part == "glas" ? nil : part == "hair" ? 0.16 : part == "brow" ? 0.10 : part == "bear" ? 0.30 : 0.25
                        pbr.faceCulling = .none
                    } else {
                        pbr.blending = .opaque
                    }
                    #if targetEnvironment(simulator)
                    print("MJ MAT seat \(seat) \(pbr.name ?? "?")")
                    #endif
                    if Self.looks == nil { waiting.append((m, i, pbr, part)) }
                    return Self.dress(pbr, part: part, mask: masks[part + "_mask"], alpha: masks[part])
                }
                m.model = mc
            }
        }
        return true
    }

    private var waiting: [(ModelEntity, Int, PhysicallyBasedMaterial, String)] = []      // 还穿着普通材质的部位
    private var worn: TextureResource?
    private func upgrade() {
        guard Self.looks != nil, !waiting.isEmpty else { return }
        for (m, i, pbr, part) in waiting {
            guard var mc = m.model, i < mc.materials.count else { continue }
            mc.materials[i] = Self.dress(pbr, part: part, mask: masks[part + "_mask"], alpha: masks[part])
            m.model = mc
        }
        waiting = []
        if let worn { wearFace(worn) }
    }
    /// 人物专用的材质（Tools/make_shader.py 生成的 People*.usda）：皮肤透光、布料毛边、褶皱里有影子。
    private struct Looks { let solid, soft: ShaderGraphMaterial, white, bump: TextureResource, plain: [TextureResource] }
    private static var looks: Looks?
    static var dressed: Bool { looks != nil }
    private static var readying: Task<Void, Never>?
    /// 四个人同时进来也只编译一次。
    static func prepareLooks() async {
        if readying == nil { readying = Task { await makeLooks() } }
        await readying?.value
    }
    private static func makeLooks() async {
        let t0 = CFAbsoluteTimeGetCurrent(); defer { debugLog(String(format: "MJ 人物材质 %.2f 秒", CFAbsoluteTimeGetCurrent() - t0)) }
        guard looks == nil else { return }
        func graph(_ n: String) async throws -> ShaderGraphMaterial {
            guard let u = Bundle.main.url(forResource: "People" + n, withExtension: "usda") ?? Bundle.main.url(forResource: "People" + n, withExtension: "usda", subdirectory: "Room") else { throw CocoaError(.fileNoSuchFile) }
            return try await ShaderGraphMaterial(named: "/People/" + n, from: try Data(contentsOf: u))
        }
        func dot(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) async -> TextureResource? {
            guard let c = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            c.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
            guard let i = c.makeImage() else { return nil }
            return try? await TextureResource(image: i, options: .init(semantic: .raw))
        }
        do {
            async let a = graph("Solid"), b = graph("Soft")
            let (solid, soft) = try await (a, b)
            guard let w = await dot(1, 1, 1), let n = await dot(0.5, 0.5, 1), let cloth = await dot(0, 1, 0), let skin = await dot(1, 1, 0) else { return }
            looks = Looks(solid: solid, soft: soft, white: w, bump: n, plain: [cloth, skin])
        } catch { debugLog("MJ 人物材质读不出来：\(error)") }
    }
    private static func dress(_ m: PhysicallyBasedMaterial, part: String, mask: TextureResource?, alpha: TextureResource?) -> any Material {
        guard part != "glas", let l = looks, let color = m.baseColor.texture?.resource else { return m }
        var c = alpha == nil ? l.solid : l.soft
        do {
            try c.setParameter(name: "color", value: .textureResource(color))
            try c.setParameter(name: "bump", value: .textureResource(m.normal.texture?.resource ?? l.bump))
            try c.setParameter(name: "rough", value: .textureResource(m.roughness.texture?.resource ?? l.white))
            try c.setParameter(name: "mask", value: .textureResource(mask ?? l.plain[part == "face" || part == "skin" || part.hasPrefix("gfac") ? 1 : 0]))
            if let alpha { try c.setParameter(name: "alpha", value: .textureResource(alpha)) }
        } catch { debugLog("MJ 人物材质 \(part)：\(error)"); return m }
        c.faceCulling = alpha == nil ? .back : .none
        return c
    }

    // 模型坐标 ↔ 座位坐标。每帧要换算几十次，逐次去问系统很慢；只有骨盆挪了位置才会变，记下来自己乘
    private var toSeat = matrix_identity_float4x4, toModel = matrix_identity_float4x4
    private func refreshFrame() { toSeat = model.transformMatrix(relativeTo: root); toModel = toSeat.inverse }
    private func here(_ p: SIMD3<Float>) -> SIMD3<Float> { (toSeat * SIMD4(p, 1)).xyz }
    private func outside(_ d: SIMD3<Float>) -> SIMD3<Float> { (toSeat * SIMD4(d, 0)).xyz }
    private func inside(_ d: SIMD3<Float>) -> SIMD3<Float> { (toModel * SIMD4(d, 0)).xyz }

    /// 量身材：腿多长、站着时骨盆多高、脚底在哪、嘴在哪。
    private func measure() {
        let sole = model.visualBounds(relativeTo: root).min.y
        let up = seatPos(j.pelvis).y - (seatPos(j.thigh[0]).y + seatPos(j.thigh[1]).y) / 2
        let leg = simd_length(seatPos(j.calf[0]) - seatPos(j.thigh[0])) + simd_length(seatPos(j.foot[0]) - seatPos(j.calf[0]))
        build.ankle = min(0.13, max(0.05, seatPos(j.foot[0]).y - sole))
        build.stand = build.ankle + leg * 0.985 + up
        let toRoot = simd_normalize(model.orientation(relativeTo: root))
        for s in 0..<2 { footBind[s] = toRoot * rot(chain(j.foot[s])) }
        let keys = names.map(Self.key)
        func at(_ k: String) -> SIMD3<Float>? { keys.firstIndex(of: k).map(seatPos) }
        if let l = at("bip01leye"), let r = at("bip01reye") {
            let eyes = (l + r) / 2
            let lips = at("bip01lmouthcorner").flatMap { a in at("bip01rmouthcorner").map { (a + $0) / 2 + SIMD3<Float>(0, 0, -0.016) } } ?? eyes + SIMD3<Float>(0, -0.066, -0.022)
            mouthLocal = (chain(j.head).inverse * SIMD4(model.convert(position: lips, from: root), 1)).xyz
        }
        #if targetEnvironment(simulator)
        print("MJ build seat \(seat) stand \(build.stand) ankle \(build.ankle) leg \(leg)")
        #endif
    }

    // MARK: 手指与表情

    private func setupFingersAndFace(find: (String) -> Int) {
        let M = modelMatrices()
        func inParent(_ i: Int, _ v: SIMD3<Float>) -> SIMD3<Float> {       // 方向：模型空间 → 父关节空间
            parent[i] >= 0 ? rot(M[parent[i]]).inverse.act(v) : v
        }
        for (s, c) in ["l", "r"].enumerated() {
            let index = find("bip01\(c)finger1"), pinky = find("bip01\(c)finger4"), mid = find("bip01\(c)finger2"), mid1 = find("bip01\(c)finger21")
            guard index >= 0, pinky >= 0, mid >= 0, mid1 >= 0 else { continue }
            let dir = simd_normalize(pos(M[mid1]) - pos(M[mid]))
            let across = simd_normalize(pos(M[index]) - pos(M[pinky]))     // 小指 → 食指
            let palm = simd_normalize(s == 0 ? simd_cross(dir, across) : simd_cross(across, dir))
            let curl = simd_normalize(simd_cross(dir, palm))
            if j.hand[s] >= 0 { palmLocal[s] = rot(M[j.hand[s]]).inverse.act(palm) }
            for f in 1...4 {
                let loose = Float(f - 1) * 0.05
                for (seg, rest, hold) in [("", 0.16 + loose, 0.34 + loose), ("1", 0.28 + loose, 0.62), ("2", 0.18, 0.40)] as [(String, Float, Float)] {
                    let i = find("bip01\(c)finger\(f)\(seg)")
                    if i >= 0 { fingers[s].append(Finger(joint: i, axis: inParent(i, curl), rest: rest, grip: hold)) }
                }
            }
            let t0 = find("bip01\(c)finger0"), t1 = find("bip01\(c)finger01"), t2 = find("bip01\(c)finger02")
            if t0 >= 0, t1 >= 0, t2 >= 0 {
                let td = simd_normalize(pos(M[t1]) - pos(M[t0]))
                let axis = simd_normalize(simd_cross(td, simd_normalize(palm - across * 0.4)))
                for (i, r, g) in [(t0, 0.10, 0.42), (t1, 0.08, 0.25), (t2, 0.10, 0.30)] as [(Int, Float, Float)] {
                    // 拇指根部还能绕手掌的长轴转过来，跟其他手指对捏
                    fingers[s].append(Finger(joint: i, axis: inParent(i, axis), rest: r, grip: g, thumb: true, across: i == t0 ? inParent(i, s == 0 ? -dir : dir) : nil))
                }
            }
        }
        for (s, c) in ["l", "r"].enumerated() {
            let t = [("01", "02"), ("11", "12"), ("21", "22")].map { (find("bip01\(c)finger" + $0.0), find("bip01\(c)finger" + $0.1)) }
            if t.allSatisfy({ $0.0 >= 0 && $0.1 >= 0 }) { tips[s] = t }
        }
        for n in ["blink", "jawopen", "smilel", "smiler", "browup"] {
            let i = find("morph" + n), e = find("morphend" + n)
            if i >= 0, e >= 0 { morphs[n] = (i, bind[i].rotation.act(bind[i].scale * bind[e].translation)) }
        }
        let eyeL = find("bip01leye"), eyeR = find("bip01reye"), pelvis = find("bip01pelvis"), head = find("bip01head")
        guard eyeL >= 0, eyeR >= 0, pelvis >= 0, head >= 0 else { return }
        let between = pos(M[eyeL]) - pos(M[eyeR])
        let unit = simd_length(between) * 0.17                              // 眼裂高度当作单位长度
        var upV = pos(M[head]) - pos(M[pelvis])
        upV -= simd_dot(upV, simd_normalize(between)) * simd_normalize(between)
        upV = simd_normalize(upV) * unit
        let leftV = simd_normalize(between) * unit
        for side in ["l", "r"] {                                            // 眼皮骨的转轴在眼球中心，转动就是开合
            for part in ["lidtop", "lidbottom", "eye"] {
                let i = find("bip01\(side)\(part)")
                if i >= 0 { lids[side + part] = (i, inParent(i, simd_normalize(leftV))) }
            }
        }
        func offset(_ i: Int, _ v: SIMD3<Float>) -> SIMD3<Float> {
            guard parent[i] >= 0 else { return v }
            let m = M[parent[i]]
            let a = simd_float3x3(SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z), SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z),
                                  SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z))
            return a.inverse * v
        }
        for n in ["mouthcorner", "cheek", "innereyebrow", "outereyebrow", "upperlip"] {
            for side in ["l", "r"] {
                let i = find("bip01\(side)\(n)")
                if i >= 0 { face[side + n] = FacePart(joint: i, up: offset(i, upV), out: offset(i, side == "l" ? leftV : -leftV)) }
            }
        }
        let jaw = find("bip01mjaw")
        if jaw >= 0 {
            face["jaw"] = FacePart(joint: jaw, up: .zero, out: .zero)
            jawAxis = inParent(jaw, simd_normalize(leftV))
        }
    }

    /// 0.3 以上表示“用指尖”：目标点对准拇指和食指、中指之间；以下表示“用手掌”。
    func setGrip(_ side: Int, _ amount: Float) { if amount > 0.05 { engage(side) }; gripGoal[side] = amount; pinchGoal[side] = amount >= 0.3 ? 1 : 0 }
    private var pinch: [Float] = [0, 0], pinchGoal: [Float] = [0, 0]
    private var tips: [[(Int, Int)]] = [[], []]             // 每只手：拇指、食指、中指的（中节，末节）
    private var curlScale: [Float] = [1, 1], thumbScale: [Float] = [1, 1], oppose: [Float] = [0, 0]

    private func bend(_ f: Finger, _ s: Int, _ g: Float, wobble: Float = 0) -> simd_quatf {
        let a = f.rest + (f.grip * (f.thumb ? thumbScale[s] : curlScale[s]) - f.rest) * g + wobble
        var q = simd_quatf(angle: a, axis: f.axis) * bind[f.joint].rotation
        if let x = f.across { q = simd_quatf(angle: oppose[s] * g, axis: x) * q }
        return q
    }

    private func tip(_ t: (Int, Int)) -> SIMD3<Float> {     // 末节关节再往前一节就是指尖
        let a = seatPos(t.0), b = seatPos(t.1)
        return b + (b - a) * 0.85
    }
    /// 拇指尖和食指、中指尖的中点：牌就该在这里。
    private func pinchPoint(_ s: Int) -> SIMD3<Float>? {
        guard tips[s].count == 3 else { return nil }
        return tip(tips[s][0]) * 0.5 + (tip(tips[s][1]) + tip(tips[s][2])) * 0.25
    }
    /// 各人手大小不同：试出手指该弯多少，捏合时指尖间距正好一张牌宽。
    private func calibratePinch() {
        for s in 0..<2 where tips[s].count == 3 {
            var best: (cost: Float, gap: Float, c: Float, t: Float, o: Float) = (9, 0, 1, 1, 0)
            for c in stride(from: Float(0.7), through: 2.0, by: 0.15) {
                for t in stride(from: Float(0), through: 3, by: 0.5) {
                    for o in stride(from: Float(-1.2), through: 1.2, by: 0.2) {
                        curlScale[s] = c; thumbScale[s] = t; oppose[s] = o
                        for f in fingers[s] { local[f.joint].rotation = bend(f, s, 1) }
                        let gap = simd_length(tip(tips[s][0]) - (tip(tips[s][1]) + tip(tips[s][2])) / 2)
                        let cost = abs(gap - 0.034) + 0.002 * abs(c - 1.2) + 0.0015 * abs(t - 1) + 0.002 * abs(o)      // 够用就行，别把手指掰得太夸张
                        if cost < best.cost { best = (cost, gap, c, t, o) }
                    }
                }
            }
            (curlScale[s], thumbScale[s], oppose[s]) = (best.c, best.t, best.o)
            #if targetEnvironment(simulator)
            print("MJ pinch seat \(seat) side \(s) gap \(best.gap) curl \(best.c) thumb \(best.t) oppose \(best.o)")
            #endif
        }
        local = bind
    }
    func talk(_ seconds: Float) { talkLeft = max(talkLeft, seconds) }
    func setMood(_ value: Float, seconds: Float) { moodGoal = value; moodLeft = seconds }
    func play(_ e: Emote, seconds: Float) { emote = e; emoteLeft = seconds; emoteT = 0 }
    func apply(_ l: Guise) {
        resting = l.rest.flatMap(Emote.find)
        sculpt = Dictionary(uniqueKeysWithValues: FaceShape.allCases.map { ($0.key, l.shape[$0.rawValue]) })
    }
    /// 换脸：把脸那块贴图换成自己的；nil = 换回来。
    func wearFace(_ t: TextureResource?) {
        worn = t
        for (m, i, old) in ownFace {
            guard var mc = m.model else { continue }
            if var g = mc.materials[i] as? ShaderGraphMaterial, let c = t ?? old?.resource {
                try? g.setParameter(name: "color", value: .textureResource(c)); mc.materials[i] = g; m.model = mc
                continue
            }
            guard var p = mc.materials[i] as? PhysicallyBasedMaterial else { continue }
            p.baseColor.texture = t.map { .init($0) } ?? old
            mc.materials[i] = p
            m.model = mc
        }
    }
    /// 表情带出来的头部动作：(点头, 歪头, 左右摇)。
    private var act: SIMD3<Float> {
        guard let e = emote else { return .zero }
        let s = e.beat > 0 ? sin(emoteT * e.beat * 2 * .pi) * e.shake : 0
        return SIMD3(e.nod + (e.id == "no" ? 0 : s), e.tilt, e.id == "no" ? s : 0) * emoteOn
    }

    /// 整套形变的脸：平时的表情打底，加上心情、说话、眨眼，再叠上正在做的表情。
    private func poseShapes(dt: Float, lid: Float) {
        var goal: [String: Float] = [:]
        let calm = 1 - emoteOn
        if let r = resting { for (k, v) in r.w { goal[k, default: 0] += v * 0.5 * calm } }
        let happy = max(0, mood) * calm, sad = max(0, -mood) * calm
        for s in ["Left", "Right"] {
            goal["mouthSmile" + s, default: 0] += 0.85 * happy
            goal["cheekSquint" + s, default: 0] += 0.6 * happy
            goal["eyeSquint" + s, default: 0] += 0.35 * happy
            goal["mouthFrown" + s, default: 0] += 0.7 * sad
            goal["mouthPress" + s, default: 0] += 0.3 * sad
            goal["browDown" + s, default: 0] += 0.25 * sad
        }
        // 真人的脸闲着也不是木的：隔几秒抿一下嘴、皱一下眉、嘴角歪一歪，左右还不一样
        twitchIn -= dt
        if twitchIn <= 0 {
            if twitch.isEmpty { twitch = Self.twitches.randomElement()!; twitchK = .random(in: 0.5...1); twitchIn = .random(in: 0.5...1.7) }
            else { twitch = [:]; twitchIn = .random(in: 1.6...6) }
        }
        for (k, v) in twitch { goal[k, default: 0] += v * twitchK * calm }
        goal["mouthSmileLeft", default: 0] += (0.07 + 0.05 * easy) * calm; goal["mouthSmileRight", default: 0] += (0.12 - 0.05 * easy) * calm      // 放松时嘴角是平的，不往下耷拉
        // 眼睛往下看牌，眼皮跟着垂；往上看，眼皮抬起来
        let droop = free == nil || performer != nil ? max(0, -eyeDir.y - 0.05) * 1.1 : 0
        goal["browInnerUp", default: 0] += 0.6 * sad + 0.10 * happy + 0.10 * max(0, drift(40, 0.9))
        goal["jawOpen", default: 0] += 0.08 * happy
        if let e = emote { for (k, v) in e.w { goal[k, default: 0] += v * emoteOn } }
        for k in Self.arkit { let now = weights[k] ?? 0; weights[k] = now + (min(1, goal[k] ?? 0) - now) * min(1, dt * 11) }
        var out = weights
        // 说话：嘴一张一合，还在圆和扁之间变
        let o = drift(41, 9)
        out["jawOpen"] = min(1, (out["jawOpen"] ?? 0) + 0.34 * mouth)
        out["mouthFunnel"] = min(1, (out["mouthFunnel"] ?? 0) + mouth * max(0, o) * 0.45)
        for s in ["Left", "Right"] {
            out["mouthStretch" + s] = min(1, (out["mouthStretch" + s] ?? 0) + mouth * max(0, -o) * 0.35)
            out["eyeWide" + s] = min(1, (out["eyeWide" + s] ?? 0) + max(0, eyeDir.y) * 1.2)
            out["eyeBlink" + s] = max(min(1, (out["eyeBlink" + s] ?? 0) + droop), lid)
            if lid > 0 { out["eyeWide" + s] = (out["eyeWide" + s] ?? 0) * (1 - lid) }
        }
        // 脸部形变要重算几千个点，四个人隔帧轮流来，60 帧下看不出差别
        faceTurn &+= 1
        #if targetEnvironment(simulator)
        if Self.noFace { return }
        #endif
        guard dt > 0.024 || (faceTurn &+ seat) & 1 == 0 else { return }
        for (e, sets) in shapes {
            guard var c = e.components[BlendShapeWeightsComponent.self] else { continue }
            for (i, names) in sets.enumerated() {
                c.weightSet[i].weights = BlendShapeWeights(names.map { sculpt[$0] ?? out[$0] ?? 0 })
            }
            e.components.set(c)
        }
    }
    private static let twitches: [[String: Float]] = [
        ["mouthPressLeft": 0.55, "mouthPressRight": 0.45], ["browDownLeft": 0.40, "browDownRight": 0.30, "eyeSquintLeft": 0.2, "eyeSquintRight": 0.2],
        ["mouthRight": 0.30, "mouthPressRight": 0.3], ["mouthLeft": 0.30, "cheekSquintLeft": 0.2], ["browInnerUp": 0.35], ["browOuterUpRight": 0.40], ["browOuterUpLeft": 0.35],
        ["mouthRollLower": 0.40], ["mouthSmileRight": 0.30, "cheekSquintRight": 0.25], ["mouthPucker": 0.28], ["noseSneerLeft": 0.25, "mouthUpperUpLeft": 0.10], ["jawOpen": 0.05],
    ]
    private var faceTurn = 0
    #if targetEnvironment(simulator)
    private static let fixedFace = ProcessInfo.processInfo.environment["MJ_FACE"]
    static var noFace = false          // 调试：看表情形变占多少
    #endif
    private var twitch: [String: Float] = [:], twitchIn: Float = .random(in: 0.5...5), twitchK: Float = 1
    private let easy = Float.random(in: -1...1)
    private static let arkit = Array(Set(Emote.all.flatMap { $0.w.keys } + twitches.flatMap(\.keys) + ["mouthSmileLeft", "mouthSmileRight", "cheekSquintLeft", "cheekSquintRight", "eyeSquintLeft", "eyeSquintRight", "mouthFrownLeft", "mouthFrownRight", "browInnerUp", "jawOpen"])).sorted()

    private func poseFingers(dt: Float) {
        for s in 0..<2 {
            grip[s] += (gripGoal[s] - grip[s]) * min(1, dt * 14)
            for f in fingers[s] {
                let w = (f.rest * 0.55 * drift(30 + Float(f.joint % 5) * 3.1 + Float(s) * 9, 1.1)) * max(0, 1 - grip[s] * 1.5)
                local[f.joint].rotation = bend(f, s, max(grip[s], 0.42 * hang[s]), wobble: w)          // 垂手时手指自然微弯
            }
        }
    }

    private func poseFace(dt: Float) {
        // 眨眼：2~6 秒一次，闭合约 0.16 秒，偶尔连眨两下
        blinkIn -= dt
        if blinkIn <= 0 { blinkT = 0; blinkIn = Int.random(in: 0..<6) == 0 ? 0.28 : Float.random(in: 2...6) }
        var lid: Float = 0
        if blinkT >= 0 {
            blinkT += dt
            lid = max(0, sin(min(1, blinkT / 0.17) * .pi))
            if blinkT > 0.17 { blinkT = -1 }
        }
        moodLeft -= dt
        if moodLeft <= 0 { moodGoal = 0 }
        mood += (moodGoal - mood) * min(1, dt * 5)
        talkLeft -= dt
        let open: Float = talkLeft > 0 ? 0.35 + 0.65 * abs(sin(breathe * 17)) : 0
        mouth += (open - mouth) * min(1, dt * 22)

        #if targetEnvironment(simulator)
        switch Self.fixedFace {     // 调试：固定表情
        case "smile": mood = 1; lid = 0
        case "sad": mood = -1; lid = 0
        case "blink": lid = 1
        case "talk": mouth = 1
        default: break
        }
        #endif
        emoteT += dt; emoteLeft -= dt
        emoteOn += ((emote != nil && emoteLeft > 0 ? 1 : 0) - emoteOn) * min(1, dt * 8)
        if emoteLeft <= 0, emoteOn < 0.02 { emote = nil }
        if !shapes.isEmpty {
            poseShapes(dt: dt, lid: lid)
            for side in ["l", "r"] { if let (i, ax) = lids[side + "eye"] { local[i].rotation = simd_quatf(angle: gaze, axis: ax) * bind[i].rotation } }
            return
        }
        // 老人物没有整套形变：拿心情和张嘴凑
        var mood = mood, mouth = mouth
        if let r = resting { mood += (r.mood * 0.5 - mood) * (1 - min(1, abs(mood))) }
        if let e = emote { mood += (e.mood - mood) * emoteOn; mouth = max(mouth, e.open * emoteOn) }
        let happy = max(0, mood), sad = max(0, -mood)
        func move(_ name: String, up: Float, out: Float = 0) {
            for side in ["l", "r"] {
                guard let p = face[side + name] else { continue }
                local[p.joint].translation = bind[p.joint].translation + p.up * up + p.out * out
            }
        }
        func morph(_ n: String, _ w: Float) {
            if let m = morphs[n] { local[m.joint].translation = bind[m.joint].translation + m.offset * w }
        }
        morph("blink", min(1, lid + 0.10 * happy))
        morph("jawopen", 0.42 * mouth + 0.04 * happy)
        morph("smilel", 0.85 * happy - 0.35 * sad)
        morph("smiler", 0.85 * happy - 0.35 * sad)
        morph("browup", 0.25 * happy + 0.55 * sad)
        for side in ["l", "r"] {
            func turn(_ n: String, _ a: Float) {
                if let (i, ax) = lids[side + n] { local[i].rotation = simd_quatf(angle: a, axis: ax) * bind[i].rotation }
            }
            turn("lidtop", lidClose * lid + 0.06 * happy)
            turn("lidbottom", -0.10 * lid - 0.10 * happy)
            turn("eye", gaze)
        }
        move("mouthcorner", up: 0.30 * happy - 0.16 * sad, out: 0.26 * happy - 0.06 * mouth)
        move("cheek", up: 0.16 * happy)
        move("upperlip", up: 0.06 * happy + 0.04 * mouth)
        move("innereyebrow", up: 0.24 + 0.10 * happy + 0.20 * sad)
        move("outereyebrow", up: 0.08 * happy - 0.05 * sad)
        if let jaw = face["jaw"] {
            local[jaw.joint].rotation = simd_quatf(angle: Self.jawSign * (0.13 * mouth + 0.02 * happy), axis: jawAxis) * bind[jaw.joint].rotation
        }
    }
    private static let jawSign: Float = 1

    // MARK: 活人感：重心、视线、手腕

    var habit: Habit { Habit.all[seat % 4] }
    func setRoll(_ side: Int, _ amount: Float) { rollGoal[side] = amount }
    func setRaise(_ side: Int, _ amount: Float) {
        if let p = performer {                                   // 托腮用真人的摸脸
            if amount > 0.5, !busy[side] { p.overlay(p.stance == .chair ? "sit_chair_idle_touch_face" : "sit_table_idle_touch_face") }
            return
        }
        raiseGoal[side] = amount
    }
    func setInterest(_ p: SIMD3<Float>?) {
        interest = p
        // 大多数时候过一小会儿才瞟过去，有时根本不看
        if p != nil, Float.random(in: 0...1) < 0.7 { glanceIn = min(glanceIn, Float.random(in: 0.12...0.55)); nextIsInterest = true }
    }
    func setPosture(_ lean: Float, seconds: Float) { postureGoal = lean; postureLeft = seconds }

    private var rollGoal: [Float] = [0, 0], roll: [Float] = [0, 0]
    private var raiseGoal: [Float] = [0, 0], raise: [Float] = [0, 0]
    private var interest: SIMD3<Float>?
    private var glance = SIMD3<Float>(0, 0.8, 0.39), glanceIn: Float = 1, nextIsInterest = false
    private var focus = SIMD3<Float>(0, 0.78, 0.3), focusVel = SIMD3<Float>()
    private var postureGoal: Float = 0, postureLeft: Float = 0
    private var shift = SIMD3<Float>(), shiftVel = SIMD3<Float>(), shiftGoal = SIMD3<Float>(), shiftIn: Float = 0   // x=左右歪 y=转 z=前后
    private var leanVel: Float = 0, twist: Float = 0, headTilt: Float = 0, headTiltGoal: Float = 0
    private var lastHand: [SIMD3<Float>?] = Array(repeating: nil, count: 2), handVel = [SIMD3<Float>(), SIMD3<Float>()]
    private let phase = Float.random(in: 0...100)

    /// 缓慢、不重复的起伏（几个不成倍数的正弦叠加）。
    private func drift(_ k: Float, _ rate: Float = 1) -> Float {
        let t = (breathe + phase) * rate + k * 17.3
        return (sin(t * 0.53) + 0.6 * sin(t * 1.17 + 1.3) + 0.35 * sin(t * 2.31 + 2.1)) / 1.95
    }

    /// 弹簧跟随：有惯性，起步和停下都不突兀。
    private static func spring<V: SIMD>(_ x: inout V, _ v: inout V, to g: V, _ w: Float, _ dt: Float) where V.Scalar == Float {
        let h = min(dt, 0.05)
        v += ((g - x) * (w * w) - v * (2 * w)) * h
        x += v * h
    }

    /// 没有明确要看的东西时，自己决定看哪：多半看自己的牌，也看河里、看别人。
    private func wander(dt: Float) {
        glanceIn -= dt
        guard glanceIn <= 0 else { return }
        let r = Float.random(in: 0...1)
        if nextIsInterest, let p = interest {
            glance = toLocal(p); nextIsInterest = false
            glanceIn = Float.random(in: 0.6...1.6)
        } else if r < 0.56 {                                                     // 自己的牌，从左扫到右
            glance = [Float.random(in: -0.26...0.12), Dim.tableY + 0.02, 0.39]
            glanceIn = Float.random(in: 0.7...2.4)
        } else if r < 0.80 {                                                     // 河里
            glance = [Float.random(in: -0.16...0.16), Dim.tableY, Float.random(in: -0.18...0.2)]
            glanceIn = Float.random(in: 0.5...1.4)
        } else {                                                                 // 看某个牌友
            glance = [SIMD3<Float>(0.72, 1.12, 0), SIMD3(-0.72, 1.12, 0), SIMD3(0.03, 1.12, -0.72)].randomElement()!
            glanceIn = Float.random(in: 0.6...1.5)
        }
        headTiltGoal = Float.random(in: -0.07...0.07)
    }

    // MARK: 骨骼工具

    private func pos(_ m: simd_float4x4) -> SIMD3<Float> { SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z) }

    private func modelMatrices() -> [simd_float4x4] {
        var M = [simd_float4x4](repeating: matrix_identity_float4x4, count: names.count)
        for i in 0..<names.count {
            let l = local[i].matrix
            M[i] = parent[i] >= 0 ? M[parent[i]] * l : l
        }
        return M
    }

    private func rot(_ m: simd_float4x4) -> simd_quatf {
        let c0 = simd_normalize(SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z))
        let c1 = simd_normalize(SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z))
        let c2 = simd_normalize(SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z))
        return simd_quatf(simd_float3x3(c0, c1, c2))
    }

    /// 单个关节的模型空间矩阵（只沿父链算，比全身重算便宜得多）。
    private func chain(_ i: Int) -> simd_float4x4 {
        var m = local[i].matrix, p = parent[i]
        while p >= 0 { m = local[p].matrix * m; p = parent[p] }
        return m
    }

    private func turnJoint(_ i: Int, _ q: simd_quatf) {
        let cur = rot(chain(i)), par = parent[i] >= 0 ? rot(chain(parent[i])) : simd_quatf(angle: 0, axis: [0, 1, 0])
        local[i].rotation = simd_normalize(par.inverse * (q * cur))
    }

    /// 在模型空间对关节 i 施加旋转 q（绕它自己的位置），换算回局部旋转。
    private func applyModelRotation(_ i: Int, _ q: simd_quatf, _ M: [simd_float4x4]) {
        let cur = rot(M[i])
        let parentRot = parent[i] >= 0 ? rot(M[parent[i]]) : simd_quatf(angle: 0, axis: [0, 1, 0])
        local[i].rotation = simd_normalize(parentRot.inverse * (q * cur))
    }

    /// 让关节 i 指向子关节 c 的方向变成 seatDir（座位坐标里的方向）。
    private func aim(_ i: Int, child c: Int, seatDir: SIMD3<Float>) {
        let from = simd_normalize(pos(chain(c)) - pos(chain(i)))
        let to = simd_normalize(inside(simd_normalize(seatDir)))
        turnJoint(i, Character.rotation(from: from, to: to))
    }

    private func seatPos(_ i: Int) -> SIMD3<Float> {
        here(pos(chain(i)))
    }

    /// 腿：脚踝钉在给定的位置，反算大腿小腿；够不着时把胯放低，不让脚离地。
    private func poseLegs(_ p: BodyPose) {
        let hub = parent[j.thigh[0]]
        if hub >= 0, abs(p.turn) + abs(p.roll) > 1e-4 {
            let q = simd_quatf(angle: p.turn, axis: [0, 1, 0]) * simd_quatf(angle: p.roll, axis: [0, 0, 1])
            turnJoint(hub, simd_quatf(angle: q.angle, axis: simd_normalize(inside(q.axis))))
        }
        let a = simd_length(seatPos(j.calf[0]) - seatPos(j.thigh[0])), b = simd_length(seatPos(j.foot[0]) - seatPos(j.calf[0])), most = (a + b) * 0.992
        let feet = p.ankle.map(toLocal)
        var drop: Float = 0
        for s in 0..<2 {
            let h = seatPos(j.thigh[s]), d = feet[s] - h, flat = simd_length(SIMD2(d.x, d.z))
            if flat < most { drop = max(drop, h.y - (feet[s].y + sqrt(most * most - flat * flat))) }
        }
        if drop > 0 { holder.position.y = p.hip - Self.pelvisHome.y - drop; refreshFrame() }
        let toRoot = simd_normalize(model.orientation(relativeTo: root))
        for s in 0..<2 {
            let sx: Float = s == 0 ? -1 : 1, H = seatPos(j.thigh[s]), v = feet[s] - H
            let d = max(abs(a - b) + 0.02, min(a + b - 0.002, simd_length(v))), u = simd_normalize(v)
            let c = max(-1, min(1, (a * a + d * d - b * b) / (2 * a * d))), out = p.footYaw[s] - p.yaw
            var k = simd_quatf(angle: out * 0.7, axis: [0, 1, 0]).act(SIMD3<Float>(sx * 0.10, 0.02, -1))        // 膝盖朝脚尖的方向
            k = simd_normalize(k - simd_dot(k, u) * u)
            let K = H + u * (a * c) + k * (a * sqrt(max(0, 1 - c * c)))
            aim(j.thigh[s], child: j.calf[s], seatDir: K - H)
            aim(j.calf[s], child: j.foot[s], seatDir: H + u * d - K)
            let want = simd_quatf(angle: out, axis: [0, 1, 0]) * simd_quatf(angle: -p.footPitch[s], axis: [1, 0, 0]) * footBind[s]
            let par = toRoot * rot(chain(parent[j.foot[s]]))
            local[j.foot[s]].rotation = simd_normalize(par.inverse * want)
        }
    }

    // MARK: TablePerson

    func world(_ l: SIMD3<Float>) -> SIMD3<Float> { framePos + frameRot.act(l) }

    func setFree(_ p: BodyPose?) {
        free = p
        if let p {
            frameRot = simd_quatf(angle: p.yaw, axis: [0, 1, 0])
            let hip = SIMD3<Float>(p.ground.x, 0, p.ground.z)
            framePos = hip - frameRot.act([0, 0, Self.pelvisHome.z])
            holder.position = [p.sway, p.hip - Self.pelvisHome.y, 0]
        } else {
            frameRot = seatRot; framePos = .zero; holder.position = .zero
        }
        root.orientation = frameRot; root.position = framePos
        refreshFrame()
    }
    func tableAnkles() -> [SIMD3<Float>] {
        if performer != nil { return (0..<2).map { let a = clipAnkle($0); return seatRot.act([a.x, a.y, a.z + Self.pelvisHome.z]) } }
        // 跟 update 里的坐姿一致
        let a = simd_length(seatPos(j.calf[0]) - seatPos(j.thigh[0])), b = simd_length(seatPos(j.foot[0]) - seatPos(j.calf[0]))
        let saved = local; local = bind; defer { local = saved }
        return (0..<2).map { s in
            let sx: Float = s == 0 ? -1 : 1, h = seatPos(j.thigh[s]) - holder.position
            return seatRot.act(h + simd_normalize(SIMD3(sx * 0.08, -0.12, -1)) * a + simd_normalize(SIMD3<Float>(0, -1, -0.12)) * b)
        }
    }
    var mouthPoint: SIMD3<Float> {
        guard let m = mouthLocal else { return world([0, 1.1, 0.66]) }
        return model.convert(position: (chain(j.head) * SIMD4(m, 1)).xyz, to: nil)
    }
    func armState(_ s: Int) -> String { String(format: "占 %.2f 环内差 %.0f 拉伸 %.2f 手速 %.2f ", hold[s], gaps[s] * 1000, stretch[s], simd_length(handVel[s])) }
    func fingertip(_ side: Int) -> SIMD3<Float>? { pinchPoint(side).map(world) }
    func setSip(_ side: Int, _ amount: Float) { sipGoal[side] = amount; if amount > 0 { engage(side) } }
    func setNod(_ amount: Float) { nodGoal = amount }
    func setSide(_ amount: Float) { sideGoal = amount }
    private var sideGoal: Float = 0, sideLean: Float = 0

    func restPoint(_ side: Int) -> SIMD3<Float> {
        // 第一人称时手收在桌沿下（大腿上），不挡自己的牌
        if firstPerson { return world([side == 0 ? -0.2 : 0.2, Dim.tableY - 0.08, 0.6]) }
        let p = habit.rest.randomElement()!
        return world([(side == 0 ? -1 : 1) * p.x + Float.random(in: -0.012...0.012), Dim.tableY + p.y, p.z + Float.random(in: -0.008...0.008)])
    }

    func setFirstPerson(_ on: Bool) {
        firstPerson = on
        for side in 0..<2 { effectors[side].position = restPoint(side); tracked[side] = nil; if performer != nil { letGo(side) } }
        if !on, j.head >= 0 { local[j.head].scale = bind[j.head].scale }
    }

    // MARK: 真人动作

    private(set) var performer: Performer?
    private var boneOf: [Int] = []                       // 关节 → 动作数据里的骨头，-1 = 没有
    private var basis: [simd_quatf] = []                 // 对齐到参考站姿后的朝向
    private var toRootRot = simd_quatf(angle: 0, axis: [0, 1, 0])
    private var headRest = simd_quatf(angle: 0, axis: [0, 1, 0])
    private var refAnkle: Float = 0.1
    private(set) var motionScale: Float = 1
    private var busy = [false, false], hold: [Float] = [0, 0], easing = [false, false]        // 手被牌局、茶杯占着：0 = 跟真人动作走，1 = 听指挥
    private var tracked: [SIMD3<Float>?] = [nil, nil]
    private var eyeDir = SIMD3<Float>(0, -0.2, -1)
    private func engage(_ s: Int) { busy[s] = true; easing[s] = false }
    func letGo(_ s: Int) { busy[s] = false; easing[s] = true }

    private func hire(woman: Bool) {
        guard let p = Performer(woman: woman) else { return }
        let r = woman ? p.lib.woman : p.lib.man, keys = names.map(Self.key), M = modelMatrices()
        toRootRot = simd_normalize(model.orientation(relativeTo: root))
        boneOf = keys.map { k in k.hasPrefix("bip01") ? p.lib.bones.firstIndex(of: String(k.dropFirst(5))) ?? -1 : -1 }
        var at = [Int](repeating: -1, count: p.lib.bones.count)
        for (i, b) in boneOf.enumerated() where b >= 0 { at[b] = i }
        func bone(_ n: String) -> Int { p.lib.bones.firstIndex(of: n) ?? -1 }
        basis = names.indices.map { toRootRot * rot(M[$0]) }
        headRest = basis[j.head]
        // 手臂、腿、手指：站姿不一样（有人是 T 字、有人是 A 字），先转到参考站姿那个方向
        for s in ["l", "r"] {
            var chains = [[s + "upperarm", s + "forearm", s + "hand", s + "finger2"], [s + "thigh", s + "calf", s + "foot"]]
            for f in 0..<5 { chains.append([s + "finger\(f)", s + "finger\(f)1", s + "finger\(f)2"]) }
            for c in chains {
                var last = simd_quatf(angle: 0, axis: [0, 1, 0])
                for (k, n) in c.enumerated() {
                    if k > 0, c.count == 4, k == 3 { break }                                        // finger2 只用来量手的方向
                    let b = bone(n), i = b >= 0 ? at[b] : -1
                    guard i >= 0 else { continue }
                    if n.hasSuffix("foot") { continue }
                    if k + 1 < c.count, let nb = Optional(bone(c[k + 1])), nb >= 0, at[nb] >= 0, simd_length(r.dirs[b]) > 0.5 {
                        let d = toRootRot.act(pos(M[at[nb]]) - pos(M[i]))
                        last = Character.rotation(from: simd_normalize(d), to: r.dirs[b])
                    }
                    basis[i] = last * basis[i]
                }
            }
        }
        let leg = simd_length(seatPos(j.calf[0]) - seatPos(j.thigh[0])) + simd_length(seatPos(j.foot[0]) - seatPos(j.calf[0]))
        motionScale = leg / r.leg; refAnkle = r.ankle
        performer = p
    }
    func clipAnkle(_ f: Int) -> SIMD3<Float> {
        guard let p = performer?.pose else { return .zero }
        let d = (p.feet[f] - p.pelvis) * motionScale
        return [d.x, build.ankle + max(-0.01, (p.feet[f].y - refAnkle) * motionScale), d.z]
    }

    /// 把动作套上来：从根往下，一根根算出相对父骨头的转角。
    private var turned: [simd_quatf] = []
    private func wear(_ p: MotionPose) {
        if turned.count != names.count { turned = basis }
        for i in names.indices {
            let up = parent[i] >= 0 ? turned[parent[i]] : toRootRot
            if boneOf[i] >= 0 {
                turned[i] = p.q[boneOf[i]] * basis[i]
                local[i].rotation = simd_normalize(up.inverse * turned[i])
            } else { turned[i] = up * local[i].rotation }
        }
    }
    private func rootRot(_ i: Int) -> simd_quatf { toRootRot * rot(chain(i)) }
    private func setRootRot(_ i: Int, _ q: simd_quatf) {
        let up = parent[i] >= 0 ? rootRot(parent[i]) : toRootRot
        local[i].rotation = simd_normalize(up.inverse * q)
    }
    /// 三节骨头够到目标：弯的方向照真人的来，末端朝向不变。
    private func reachJoint(_ a: Int, _ b: Int, _ c: Int, to goal: SIMD3<Float>, end: simd_quatf) {
        let A = seatPos(a), B = seatPos(b), E = seatPos(c), la = simd_length(B - A), lb = simd_length(E - B)
        let v = goal - A, d = max(abs(la - lb) + 0.01, min(la + lb - 0.0015, simd_length(v))), u = simd_normalize(v)
        guard simd_length(E - A) > 1e-3 else { return }
        var k = Character.rotation(from: simd_normalize(E - A), to: u).act(B - A)
        k -= simd_dot(k, u) * u
        guard simd_length(k) > 1e-4 else { return }
        let cosA = max(-1, min(1, (la * la + d * d - lb * lb) / (2 * la * d))), N = A + u * (la * cosA) + simd_normalize(k) * (la * sqrt(max(0, 1 - cosA * cosA)))
        aim(a, child: b, seatDir: N - A)
        aim(b, child: c, seatDir: A + u * d - N)
        setRootRot(c, end)
    }

    private func perform(_ p: Performer, dt: Float) {
        for s in 0..<2 {                                          // 有人在挪这只手的目标点，就是有活干了
            let e = effectors[s].position
            if let l = tracked[s], !easing[s], simd_length(e - l) > 0.002 { busy[s] = true }
            hold[s] = max(0, min(1, hold[s] + (busy[s] ? dt / 0.24 : -dt / 0.60)))
        }
        p.handsFree = !firstPerson && !busy[0] && !busy[1] && hold[0] + hold[1] < 0.02
        if free == nil, p.stance == .chair { p.settle(.table, fade: 0.01) }      // 直接上桌、牌局里换人
        if !p.stepped { p.step(dt) }
        p.take()
        if firstPerson {                                          // 自己看自己：身子坐正别挡镜头，手臂和手指照真人的动
            var own = p.pose
            let still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            for (k, n) in p.lib.bones.enumerated() where ["pelvis", "spine", "spine1", "spine2", "neck", "head"].contains(n) { own.q[k] = still }
            wear(own)
        } else { wear(p.pose) }
        let w = hold.map { $0 * $0 * (3 - 2 * $0) }

        // 腿：脚踩在该踩的地方
        for s in 0..<2 {
            var goal: SIMD3<Float>, face = rootRot(j.foot[s])
            if let f = free { goal = toLocal(f.ankle[s]); face = simd_quatf(angle: f.footYaw[s] - f.yaw, axis: [0, 1, 0]) * face }
            else { let a = clipAnkle(s); goal = [a.x, a.y, a.z + Self.pelvisHome.z] }
            goal.y = max(goal.y, build.ankle * 0.9)
            reachJoint(j.thigh[s], j.calf[s], j.foot[s], to: goal, end: face)
        }

        // 够东西时再弯腰、欠身、转肩
        let spine = j.spine1 >= 0 ? j.spine1 : j.spine, hip = seatPos(spine)
        var stoop: Float = 0, up: Float = 0, out: [Float] = [0, 0]
        for s in 0..<2 where w[s] > 0.01 && sip[s] < 0.3 {
            let t = toLocal(aims[s] ?? effectors[s].position) + SIMD3<Float>(0, 0.055, 0.045), arm = seatPos(j.upper[s]) - hip
            let len = 0.93 * (simd_length(seatPos(j.fore[s]) - seatPos(j.upper[s])) + simd_length(seatPos(j.hand[s]) - seatPos(j.fore[s])))
            let across = min(1, max(0, (abs(t.x - arm.x - hip.x) - 0.22) / 0.16))          // 斜着够墙角要多探一点
            let most: Float = 0.24 + (0.36 + 0.12 * across) * min(1, max(0, (0.36 - t.z) / 0.26))
            var th: Float = 0, r: Float = 0
            while th < most, simd_length(hip + simd_quatf(angle: -th, axis: [1, 0, 0]).act(arm) - t) > len { th += 0.03 }
            if free == nil, th >= 0.58 { while r < 0.40, simd_length(hip + SIMD3(0, 0.22 * r, -r) + simd_quatf(angle: -th, axis: [1, 0, 0]).act(arm) - t) > len { r += 0.02 } }
            stoop = max(stoop, th * w[s]); up = max(up, r * w[s])
            out[s] = max(0, min(0.45, 0.46 - t.z)) * w[s]
        }
        postureLeft -= dt
        if postureLeft <= 0 { postureGoal = 0 }
        if firstPerson { stoop = 0; up = 0; out = [0, 0] }
        sideLean += (sideGoal - sideLean) * min(1, dt * 4.5)
        let h = min(dt, 0.05), target = firstPerson ? 0 : max((free?.lean ?? 0) + postureGoal + (emote?.lean ?? 0) * emoteOn, stoop)
        leanVel += ((target - lean) * 90 - leanVel * 18) * h; lean += leanVel * h
        riseVel += ((up - rise) * 90 - riseVel * 19) * h; rise += riseVel * h
        twist += ((out[1] - out[0]) * 0.55 - twist) * min(1, dt * 7)
        let side = simd_normalize(inside([1, 0, 0])), vertical = simd_normalize(inside([0, 1, 0]))
        if abs(sideLean) > 0.002, !firstPerson { turnJoint(spine, simd_quatf(angle: -sideLean, axis: simd_normalize(inside([0, 0, 1])))) }
        // 腰背分两节弯，不是一块板折下去
        turnJoint(spine, simd_quatf(angle: -lean * 0.58, axis: side) * simd_quatf(angle: twist * 0.5, axis: vertical))
        if j.spine2 >= 0 { turnJoint(j.spine2, simd_quatf(angle: -lean * 0.42, axis: side) * simd_quatf(angle: twist * 0.5 + chestYaw, axis: vertical)) }
        if rise > 0.002 {
            let v = inside([0, 0.22, -1]) * rise
            local[spine].translation += (parent[spine] >= 0 ? rot(chain(parent[spine])) : simd_quatf(angle: 0, axis: [0, 1, 0])).inverse.act(v)
        }

        // 手指
        for s in 0..<2 {
            grip[s] += (gripGoal[s] - grip[s]) * min(1, dt * 14)
            if w[s] > 0.001 { for f in fingers[s] { local[f.joint].rotation = MotionPose.mix(local[f.joint].rotation, bend(f, s, grip[s]), w[s]) } }
        }
        if !firstPerson { poseFace(dt: dt) }

        // 头要先转好再放手：这套骨骼的锁骨挂在脖子上，放好手再转头，整条手臂会跟着甩出去，指尖能偏十几厘米
        let natural = (0..<2).map { (at: seatPos(j.hand[$0]), rot: rootRot(j.hand[$0])) }
        if firstPerson { local[j.head].scale = SIMD3(repeating: 0.001) } else { look(dt: dt) }

        // 手臂：闲着照真人的样子放，有活时过渡到精确够位置
        for s in 0..<2 {
            roll[s] += (rollGoal[s] - roll[s]) * min(1, dt * 11)
            pinch[s] += (pinchGoal[s] - pinch[s]) * min(1, dt * 12)
            sip[s] += (sipGoal[s] - sip[s]) * min(1, dt * 7)
            raise[s] = 0; hang[s] = 0
            if w[s] < 0.999 {
                var wrist = natural[s].at
                let end = natural[s].rot
                if free == nil || p.stance == .table {            // 桌边：手搁在台面上，别压着自己的牌
                    let near = 1 - ease(0.10, 0.26, wrist.y - Dim.tableY), over = 1 - ease(0.60, 0.72, wrist.z)
                    let low = Dim.tableY + 0.052, back: Float = firstPerson ? 0.70 : 0.545      // 自己的手再往后收一点，别挡着牌
                    if firstPerson { wrist.x += (s == 0 ? -1 : 1) * 0.05 }
                    let on = SIMD3(wrist.x, low + max(0, wrist.y - low) * 0.5, max(wrist.z, back + (wrist.z - 0.40) * 0.35))
                    wrist = simd_mix(wrist, on, SIMD3(repeating: near * over))
                    wrist.y = max(wrist.y, low - 0.25 * ease(0.58, 0.72, wrist.z))
                    if firstPerson { wrist.z = max(wrist.z, 0.70); wrist.y = min(wrist.y, low) }          // 自己的手闲着就搁在桌沿外，不举到眼前挡牌
                }
                if Self.watchPops { probe[s] = [seatPos(j.hand[s]), wrist, seatPos(j.upper[s]), seatPos(j.fore[s])] }
                reachJoint(j.upper[s], j.fore[s], j.hand[s], to: wrist, end: end)
            }
            let arm = [j.upper[s], j.fore[s], j.hand[s]], real = arm.map { local[$0] }
            if w[s] > 0.001 {
                for i in arm { local[i] = bind[i] }
                let q = toLocal(effectors[s].position)
                if let l = lastHand[s], dt > 0.0005 { handVel[s] += ((q - l) / dt - handVel[s]) * min(1, dt * 16) }
                lastHand[s] = q
                solveArm(s)
                if w[s] < 0.999 { for (k, i) in arm.enumerated() { local[i].rotation = blendArm(s * 3 + k, real[k].rotation, local[i].rotation, w[s]); local[i].translation = simd_mix(real[k].translation, local[i].translation, SIMD3(repeating: w[s])) } }
                if pinchGoal[s] > 0.5, let t = pinchPoint(s) { gaps[s] = simd_length(t - (q - [0, 0.022, 0])) } else { gaps[s] = 0 }
            } else { armFrom[s * 3] = nil; armFrom[s * 3 + 1] = nil; armFrom[s * 3 + 2] = nil; gaps[s] = 0; lastHand[s] = nil; handVel[s] = .zero; stretch[s] = 1 }
            if !busy[s], hold[s] < 0.02 {                         // 目标点跟着手走，下次伸手从手真正在的地方出发
                let W = seatPos(j.hand[s]), d = W - seatPos(j.upper[s]), f = simd_normalize(SIMD3(d.x, 0, d.z) + SIMD3<Float>(0, 0, -0.001))
                effectors[s].position = world(W + f * 0.07 - [0, 0.020, 0]); easing[s] = false
            }
            tracked[s] = effectors[s].position
        }
        if free == nil { keepOffTiles(dt) }
        push()
        if Self.watchPops { checkPops(dt) }
    }

    // MARK: 手不穿牌

    private var yield = [SIMD3<Float>](repeating: .zero, count: 2)          // 整只手让开多少
    private var yieldVel = [SIMD3<Float>](repeating: .zero, count: 2)
    private var spread = [[Float]](repeating: [0, 0, 0, 0, 0], count: 2)    // 每根手指张开多少

    /// 第 f 根手指（0...3 食指到小指，4 拇指）伸开 e 以后，从指根到指尖取几个点。
    private func fingerPoints(_ s: Int, _ f: Int, _ base: simd_float4x4, _ e: Float) -> (pts: [SIMD3<Float>], rots: [simd_quatf]) {
        var m = base, p: [SIMD3<Float>] = [], r: [simd_quatf] = []
        for k in 0..<3 {
            let g = fingers[s][f * 3 + k]
            var t = local[g.joint]
            if e > 0 {
                let rel = t.rotation * bind[g.joint].rotation.inverse, now = 2 * atan2(simd_dot(rel.imag, g.axis), rel.real)      // 现在弯着多少
                let a = k == 0 ? e : max(0, min(e * 0.8, now + 0.04))                                                        // 指根可以往上翘，后两节最多伸直
                t.rotation = simd_quatf(angle: -a, axis: g.axis) * t.rotation
            }
            r.append(t.rotation)
            m = m * t.matrix
            p.append(here(pos(m)))
        }
        let end = p[2] + (p[2] - p[1]) * 0.85
        return ([p[0], (p[0] + p[1]) / 2, p[1], (p[1] + p[2]) / 2, p[2], (p[2] + end) / 2, end], r)
    }

    private func keepOffTiles(_ dt: Float) {
        let back = frameRot.inverse
        for s in 0..<2 where fingers[s].count == 15 {
            let W = seatPos(j.hand[s])
            var near: [TileBox] = []
            if W.y > Dim.tableY - 0.03 {
                let at = world(W)
                for b in HandContact.tiles where simd_distance_squared(b.c, at) < 0.055 { near.append(TileBox(c: toLocal(b.c), q: back * b.q, h: b.h)) }
            }
            if near.isEmpty, simd_length(yield[s]) < 0.0005, simd_length(yieldVel[s]) < 0.001, spread[s].allSatisfy({ $0 < 0.01 }) { continue }
            // 手里捏着的那张：手指贴着它就行
            let hold = pinch[s] > 0.4 ? toLocal(effectors[s].position) - SIMD3<Float>(0, 0.022, 0) : nil
            func held(_ b: TileBox) -> Bool { hold.map { simd_distance_squared($0, b.c) < 0.0009 } ?? false }
            func base() -> [simd_float4x4] { (0..<5).map { chain(parent[fingers[s][$0 * 3].joint]) } }
            var B = base()
            let off = HandContact.mode == "0"

            // 一、整只手：往上抬或往后退，哪个近走哪个
            var want = SIMD3<Float>.zero
            if hold == nil {
                var pts = (0..<5).flatMap { fingerPoints(s, $0, B[$0], 0).pts }
                pts.append((W + pts[7]) / 2)
                for _ in 0..<4 {
                    var most: Float = 0.0005, step = SIMD3<Float>.zero
                    for p in pts { for b in near {
                        let q = p + want, d = HandContact.depth(q, b, HandContact.flesh)
                        if d > most {
                            let up = HandContact.exit(q, b, HandContact.flesh, [0, 1, 0]), out = HandContact.exit(q, b, HandContact.flesh, [0, 0, 1])
                            // 正赶路的手只往上让；闲着的手哪边近走哪边，走了一边就不来回换
                            let rising = yield[s].y > yield[s].z
                            most = d; step = busy[s] || up * (rising ? 0.6 : 1) < out * (rising ? 1 : 0.6) ? [0, up, 0] : [0, 0, out]
                        }
                    } }
                    if step == .zero { break }
                    want += step + step * 0.02
                }
                want = simd_min(want, SIMD3(repeating: 0.09))
            }
Self.spring(&yield[s], &yieldVel[s], to: want, simd_length(want) > simd_length(yield[s]) ? 17 : 8, dt)
            if !off, simd_length(yield[s]) > 0.0003 {
                reachJoint(j.upper[s], j.fore[s], j.hand[s], to: W + yield[s], end: rootRot(j.hand[s]))
                B = base()
            }

            // 二、一根根手指：还碰着就张开
            var deepest: Float = 0
            for f in 0..<5 {
                func hit(_ pts: [SIMD3<Float>], _ skin: Float) -> Float {
                    var d: Float = 0
                    for p in pts.dropFirst() { for b in near { d = max(d, HandContact.depth(p, b, held(b) ? min(skin, 0.004) : skin)) } }
                    return d
                }
                var e: Float = 0, bestE: Float = 0, bestD = Float.infinity
                while e <= 1.05 {
                    let d = hit(fingerPoints(s, f, B[f], e).pts, 0.008)          // 离着 8 毫米就开始张开，来得及
                    if d < bestD - 0.0002 { bestD = d; bestE = e }
                    if d <= 0 { break }
                    e += 0.15
                }
                spread[s][f] += (bestE - spread[s][f]) * min(1, dt * (bestE > spread[s][f] ? 28 : 8))
                let now = fingerPoints(s, f, B[f], off ? 0 : spread[s][f])
                if !off, spread[s][f] > 0.004 { for k in 0..<3 { local[fingers[s][f * 3 + k].joint].rotation = now.rots[k] } }
                if HandContact.mode != nil { deepest = max(deepest, hit(now.pts, 0)) }
            }
            if HandContact.mode != nil { HandContact.note(first: firstPerson, deepest) }
        }
    }

    /// 调试 MJ_POP=1：头和手的速度一帧之内突变就记下来，找动作里的顿挫。
    private static let watchPops = ProcessInfo.processInfo.environment["MJ_POP"] != nil
    private var seen: [SIMD3<Float>] = [], pace: [SIMD3<Float>] = []
    static var pops = 0, checked = 0
    private var probe: [[SIMD3<Float>]] = [[], []], probed: [[SIMD3<Float>]] = [[], []]
    private func checkPops(_ dt: Float) {
        guard dt > 0.004, dt < 0.06 else { seen = []; pace = []; return }
        let now = [j.head, j.hand[0], j.hand[1], j.pelvis].map { root.convert(position: seatPos($0), to: nil) }
        defer { seen = now; probed = probe }
        guard seen.count == now.count else { return }
        guard pace.count == now.count else { pace = now.indices.map { (now[$0] - seen[$0]) / dt }; return }
        for k in now.indices {
            let v = (now[k] - seen[k]) / dt, jump = simd_length(v - pace[k])
            Self.checked += 1
            if jump > [1.1, 3.2, 3.2, 0.9][k] { Self.pops += 1; debugLog(String(format: "MJ POP 座位%d %@ 突变 %.1f 米/秒 动作 %@%@ 忙 %.1f/%.1f", seat, ["头", "左手", "右手", "胯"][k], jump, performer?.name ?? "", performer?.overlaying == true ? "+叠加" : "", hold[0], hold[1])); if k == 1 || k == 2 { func f(_ v: [SIMD3<Float>]) -> String { v.map { String(format: "(%.3f %.3f %.3f)", $0.x, $0.y, $0.z) }.joined() }; debugLog("   前 \(f(probed[k - 1])) 后 \(f(probe[k - 1])) 目标 \(f([toLocal(effectors[k - 1].position)])) 拉伸 \(stretch[k - 1]) dt \(dt)") } }
            pace[k] = v
        }
    }

    private var armFrom = [simd_quatf?](repeating: nil, count: 6), armTo = [simd_quatf](repeating: simd_quatf(angle: 0, axis: [0, 1, 0]), count: 6)
    /// 真人动作和够东西两种手势之间过渡，一路盯着正负号，不会半路换个方向拧。
    private func blendArm(_ i: Int, _ a: simd_quatf, _ b: simd_quatf, _ k: Float) -> simd_quatf {
        let p = armFrom[i].map { MotionPose.follow(a, $0) } ?? a, q = MotionPose.follow(b, armFrom[i] == nil ? p : armTo[i])
        armFrom[i] = p; armTo[i] = q
        return MotionPose.blend(p, q, k)
    }
    private var chestYaw: Float = 0
    private var dart = SIMD3<Float>(), dartIn: Float = 0
    /// 看东西：眼睛先到，头跟上，离得远了肩膀也转一点。
    private func look(dt: Float) {
        let eyes = seatPos(j.head) + SIMD3<Float>(0, 0.06, -0.08)
        wander(dt: dt)
        let raw = lookTarget.map { toLocal($0) } ?? (free == nil ? glance : eyes + [0, -0.25, -1.4])
        Self.spring(&focus, &focusVel, to: raw, lookTarget == nil ? 5.5 : 7.5, dt)
        let facing = (rootRot(j.head) * headRest.inverse).act([0, 0, -1])
        // 低头看牌主要靠眼睛往下看，脖子只弯一部分；以前整个头栽下去，只看得见头顶
        var aim = simd_normalize(focus - eyes)
        let flat = max(1e-3, simd_length(SIMD2(aim.x, aim.z))), dip = atan2(aim.y, flat)
        if dip < -0.30 { let e = -0.30 + (dip + 0.30) * 0.42; aim = SIMD3(aim.x / flat * cos(e), sin(e), aim.z / flat * cos(e)) }
        var q = Character.rotation(from: simd_normalize(facing), to: aim)
        // 动作本身把头埋得比该看的地方还低（挠头、揉脖子），就往回抬，别老给人看头顶
        let sunk = max(0, asin(max(-1, min(1, aim.y))) - asin(max(-1, min(1, simd_normalize(facing).y))))
        let a = q.angle, most: Float = 1.15, share: Float = min(0.95, (lookTarget == nil ? 0.42 : 0.74) + sunk * 1.1)
        if a > 1e-4 { q = simd_quatf(angle: min(a, most) * share, axis: q.axis) }
        nod += (nodGoal - nod) * min(1, dt * 7)
        headTilt += (headTiltGoal * 0.7 - headTilt) * min(1, dt * 2)
        let e = act
        q = q * simd_quatf(angle: e.z, axis: [0, 1, 0]) * simd_quatf(angle: headTilt + e.y, axis: [0, 0, 1]) * simd_quatf(angle: nod + e.x, axis: [1, 0, 0])
        headTurn = simd_slerp(headTurn, q, min(1, dt * 14))
        let sideways = headTurn.act([0, 0, -1])
        chestYaw += (max(-0.22, min(0.22, atan2(-sideways.x, -sideways.z) * 0.24)) - chestYaw) * min(1, dt * 3.5)
        let id = simd_quatf(angle: 0, axis: [0, 1, 0])
        if j.neck >= 0 { let g = rootRot(j.neck); setRootRot(j.neck, simd_slerp(id, headTurn, 0.38) * g) }
        setRootRot(j.head, (j.neck >= 0 ? simd_slerp(id, headTurn, 0.62) : headTurn) * rootRot(j.head))
        // 眼珠：直接看过去，转不过来的留给头
        let H = rootRot(j.head) * headRest.inverse, d = H.inverse.act(simd_normalize(raw - eyes))
        let yaw = max(-0.46, min(0.46, atan2(-d.x, -d.z))), pitch = max(-0.50, min(0.22, asin(max(-1, min(1, d.y)))))
        let want = SIMD3<Float>(yaw, pitch, 0)
        if simd_length(want - SIMD3(eyeDir.x, eyeDir.y, 0)) > 0.34, blinkT < 0, Float.random(in: 0...1) < 0.5 { blinkT = 0 }      // 大幅度转眼时顺带眨一下
        // 盯着一处时眼珠也在细小地跳
        dartIn -= dt
        if dartIn <= 0 { dartIn = .random(in: 0.25...1.1); dart = [.random(in: -0.030...0.030), .random(in: -0.018...0.018), 0] }
        eyeDir += (want + dart - eyeDir) * min(1, dt * 26)
        for k in ["leye", "reye"] {
            guard let (i, _) = lids[k] else { continue }
            local[i].rotation = bind[i].rotation
            let g = rootRot(i)
            setRootRot(i, H * simd_quatf(angle: eyeDir.x, axis: [0, 1, 0]) * simd_quatf(angle: eyeDir.y, axis: [1, 0, 0]) * H.inverse * g)
        }
    }
    private func push() {
        for (k, m) in skinned.enumerated() {
            let map = remap[k]
            var t = m.jointTransforms
            for idx in 0..<t.count where map[idx] >= 0 { t[idx] = local[map[idx]] }
            m.jointTransforms = t
        }
    }

    func update(dt: Float) {
        guard model != nil else { return }
        breathe += dt
        local = bind
        if let p = performer { perform(p, dt: dt); return }

        // 坐姿
        if let p = free { poseLegs(p) } else {
            for s in 0..<2 {
                let sx: Float = s == 0 ? -1 : 1
                aim(j.thigh[s], child: j.calf[s], seatDir: [sx * 0.08, -0.12, -1])
                aim(j.calf[s], child: j.foot[s], seatDir: [0, -1, -0.12])
            }
        }

        // 前倾：手要够得越远，身子探得越多
        // 两只手各自正要去的地方：算出“刚好够到”要弯多少腰；弯到头还差，就欠起身子
        let hip = seatPos(j.spine1 >= 0 ? j.spine1 : j.spine)
        var wantLean: Float = 0, wantRise: Float = 0
        if !firstPerson {
            for s in 0..<2 {
                let p = aims[s] ?? effectors[s].position
                if raise[s] > 0.3 || sip[s] > 0.3 || hang[s] > 0.4 { continue }
                let t = toLocal(p) + SIMD3<Float>(0, 0.055, 0.045)
                let arm = seatPos(j.upper[s]) - hip
                let len = 0.93 * (simd_length(seatPos(j.fore[s]) - seatPos(j.upper[s])) + simd_length(seatPos(j.hand[s]) - seatPos(j.fore[s])))
                var th: Float = 0
                // 牌在自己面前时坐着就行（左右够不着靠转身）；越往桌子对面才弯得越多
                let across = min(1, max(0, (abs(t.x - arm.x - hip.x) - 0.22) / 0.16))          // 斜着够墙角要多探一点
            let most: Float = 0.24 + (0.36 + 0.12 * across) * min(1, max(0, (0.36 - t.z) / 0.26))
                while th < most, simd_length(hip + simd_quatf(angle: -th, axis: [1, 0, 0]).act(arm) - t) > len { th += 0.03 }
                var up: Float = 0
                if free == nil, th >= 0.58 { while up < 0.40, simd_length(hip + SIMD3(0, 0.22 * up, -up) + simd_quatf(angle: -th, axis: [1, 0, 0]).act(arm) - t) > len { up += 0.02 } }
                wantLean = max(wantLean, th); wantRise = max(wantRise, up)
            }
        }
        postureLeft -= dt
        if postureLeft <= 0 { postureGoal = 0 }
        shiftIn -= dt                                                             // 隔一阵换个坐姿
        if shiftIn <= 0 {
            shiftIn = Float.random(in: 5...14)
            shiftGoal = SIMD3(Float.random(in: -0.045...0.045), Float.random(in: -0.06...0.06), Float.random(in: -0.04...0.07)) * habit.sway
        }
        Self.spring(&shift, &shiftVel, to: shiftGoal, 1.8, dt)
        let target = max((free.map { $0.lean + shift.z * (1 - max($0.hang[0], $0.hang[1])) } ?? 0.08 + shift.z) + postureGoal + (emote?.lean ?? 0) * emoteOn, wantLean)
        let h = min(dt, 0.05)
        leanVel += ((target - lean) * 110 - leanVel * 21) * h
        lean += leanVel * h
        riseVel += ((wantRise - rise) * 90 - riseVel * 19) * h
        rise += riseVel * h
        let breath = sin(breathe * 1.45 + phase) * 0.011 + drift(1) * 0.010 * habit.sway
        // 伸哪只手，肩膀就跟着送过去
        var reachOut: [Float] = [0, 0]
        for s in 0..<2 { let t = toLocal(effectors[s].position); reachOut[s] = max(0, min(0.45, 0.46 - t.z)) * (raise[s] < 0.3 && sip[s] < 0.3 && hang[s] < 0.4 ? 1 : 0) }
        twist += ((reachOut[1] - reachOut[0]) * 0.55 + shift.y + drift(2) * 0.018 * habit.sway - twist) * min(1, dt * 7)
        let leanAxis = inside([1, 0, 0])
        var M = modelMatrices()
        // 这套骨骼的大腿挂在第一节脊柱下，所以前倾转上段脊柱，腿不受影响
        let leanJoint = j.spine1 >= 0 ? j.spine1 : j.spine
        let upAxis = simd_normalize(inside([0, 1, 0])), sideAxis = simd_normalize(inside([0, 0, 1]))
        applyModelRotation(leanJoint, simd_quatf(angle: -(lean + breath), axis: simd_normalize(leanAxis))
                           * simd_quatf(angle: twist + (free?.chest ?? 0), axis: upAxis) * simd_quatf(angle: shift.x + drift(3) * 0.010 * habit.sway, axis: sideAxis), M)

        if rise > 0.002 {
            let up = inside([0, 0.22, -1]) * rise
            let pr = parent[leanJoint] >= 0 ? rot(M[parent[leanJoint]]) : simd_quatf(angle: 0, axis: [0, 1, 0])
            local[leanJoint].translation += pr.inverse.act(up)
        }

        poseFingers(dt: dt)
        if !firstPerson { poseFace(dt: dt) }

        // 手臂 IK
        for s in 0..<2 {
            roll[s] += (rollGoal[s] - roll[s]) * min(1, dt * 11)
            pinch[s] += (pinchGoal[s] - pinch[s]) * min(1, dt * 12)
            raise[s] += (raiseGoal[s] - raise[s]) * min(1, dt * 5)
            sip[s] += (sipGoal[s] - sip[s]) * min(1, dt * 7)
            hang[s] = free?.hang[s] ?? 0
            let p = toLocal(effectors[s].position)
            if let l = lastHand[s], dt > 0.0005 { handVel[s] += ((p - l) / dt - handVel[s]) * min(1, dt * 16) }
            lastHand[s] = p
            solveArm(s)
            if pinchGoal[s] > 0.5, let q = pinchPoint(s) {
                gaps[s] = simd_length(q - (p - [0, 0.022, 0]))
                if Self.logReach, gaps[s] > 0.03 { print(String(format: "MJ gap seat %d %.0fmm lean %.2f z %.2f", Int(seatRot.angle / 1.5), gaps[s] * 1000, lean, p.z)) }
            } else { gaps[s] = 0 }
        }

        // 头：转向关注点（限制幅度）
        M = modelMatrices()
        let headSeat = here(pos(M[j.head]))
        wander(dt: dt)
        let goal = (lookTarget.map { toLocal($0) } ?? glance) + SIMD3(drift(4, 1.7), drift(5, 1.4), drift(6, 1.5)) * 0.018
        Self.spring(&focus, &focusVel, to: goal, 8.5, dt)
        let want = simd_normalize(focus - headSeat)
        let fwd = SIMD3<Float>(0, free == nil ? -0.35 : -max(-0.2, min(0.8, lean + 0.05)), -1)      // 身子往前探，头本来就跟着低了
        var turn = Character.rotation(from: simd_normalize(fwd), to: want)
        turn = simd_slerp(simd_quatf(angle: 0, axis: [0, 1, 0]), turn, 0.72)
        headTilt += (headTiltGoal + 0.16 * (raise[0] - raise[1]) - headTilt) * min(1, dt * 2.5)
        nod += (nodGoal - nod) * min(1, dt * 6)
        let a = act
        turn = turn * simd_quatf(angle: a.z, axis: [0, 1, 0]) * simd_quatf(angle: headTilt + a.y, axis: [0, 0, 1]) * simd_quatf(angle: nod + a.x, axis: [1, 0, 0])
        headTurn = simd_slerp(headTurn, turn, min(1, dt * 18))
        let axisModel = inside(headTurn.axis)
        if simd_length(axisModel) > 1e-4 && abs(headTurn.angle) > 1e-4 {
            applyModelRotation(j.head, simd_quatf(angle: headTurn.angle, axis: simd_normalize(axisModel)), M)
        }

        // 第一人称：把头缩没，免得挡镜头
        if firstPerson { local[j.head].scale = SIMD3(repeating: 0.001) }

        for (k, m) in skinned.enumerated() {
            let map = remap[k]
            var t = m.jointTransforms
            for idx in 0..<t.count where map[idx] >= 0 { t[idx] = local[map[idx]] }
            m.jointTransforms = t
        }
    }

    /// 绕 axis 转动 joint，让掌心转向下方（略朝内）。
    private func rollPalm(_ s: Int, joint: Int, axis: SIMD3<Float>, share: Float) {
        guard let pl = palmLocal[s] else { return }
        let now = simd_normalize(outside(rot(chain(j.hand[s])).act(pl)))
        func flat(_ v: SIMD3<Float>) -> SIMD3<Float> { simd_normalize(v - simd_dot(v, axis) * axis) }
        let inn: Float = s == 0 ? 1 : -1
        let down = SIMD3<Float>(inn * (0.22 + 1.5 * roll[s]), -1, 0)
        var want = simd_mix(down, SIMD3<Float>(inn * 0.75, 0, 0.65), SIMD3(repeating: raise[s]))
        want = simd_mix(want, SIMD3<Float>(inn * 0.55, -0.05, 0.85), SIMD3(repeating: sip[s]))
        want = simd_mix(want, SIMD3<Float>(inn, 0, 0.25), SIMD3(repeating: hang[s]))
        let a = flat(now), b = flat(want)
        let angle = atan2(simd_dot(simd_cross(a, b), axis), simd_dot(a, b)) * share
        let ax = simd_normalize(inside(axis))
        turnJoint(joint, simd_quatf(angle: angle, axis: ax))
    }

    private func solveArm(_ s: Int) {
        // 第一人称看不到身子，够不着就让手臂伸长一点；别人最多拉伸一成
        let goal = toLocal(effectors[s].position) + SIMD3<Float>(0, 0.055, 0.045)
        let reach0 = simd_length(seatPos(j.fore[s]) - seatPos(j.upper[s])) + simd_length(seatPos(j.hand[s]) - seatPos(j.fore[s]))
        let k = max(1, min(firstPerson ? 2.9 : 1.10, simd_length(goal - seatPos(j.upper[s])) / (0.94 * reach0)))
        stretch[s] += (k - stretch[s]) * 0.5
        if stretch[s] > 1.001 { local[j.fore[s]].translation *= stretch[s]; local[j.hand[s]].translation *= stretch[s] }
        let S = seatPos(j.upper[s])
        let E0 = seatPos(j.fore[s])
        let W0 = seatPos(j.hand[s])
        let a = simd_length(E0 - S)
        let b = simd_length(W0 - E0)
        // 掌心是目标点，手腕在掌心后面约 6cm、略高
        let g = grip[s]      // 捏牌时手腕抬高、靠后，让指尖落在牌上
        let free = 1 - min(1, g * 1.4)                                            // 空手时才有细微晃动，拿着牌时手要稳
        let fs = Float(s) * 7
        var T = toLocal(effectors[s].position) + SIMD3(drift(10 + fs, 1.3), 0.3 * abs(drift(11 + fs, 1.6)), drift(12 + fs, 1.2)) * 0.0045 * free
        if raise[s] > 0.001 {       // 托腮：手跟着头走
            let chin = seatPos(j.head) + SIMD3<Float>(s == 0 ? -0.055 : 0.055, 0.0, -0.075)
            T = simd_mix(T, chin, SIMD3(repeating: raise[s]))
        }
        if hang[s] > 0.001 {        // 手臂垂着，随步子摆；往前摆时肘弯一点
            let sx: Float = s == 0 ? -1 : 1, w = self.free?.swing[s] ?? 0
            let r = reach0 / stretch[s] * (0.992 - 0.05 * max(0, w)) + 0.07         // 手腕在掌心后面 7 厘米
            T = simd_mix(T, S + SIMD3<Float>(sx * 0.055, 0, 0) + simd_quatf(angle: w, axis: [1, 0, 0]).act([0, -r, 0]), SIMD3(repeating: hang[s]))
        }
        var horiz = T - S
        horiz.y = 0
        let hdir = simd_length(horiz) > 1e-3 ? simd_normalize(horiz) : SIMD3<Float>(0, 0, -1)
        // 手腕有惯性：手往前送时手掌拖在后面，停下时甩过去一点
        let lag = simd_clamp(-handVel[s] * 0.16, SIMD3(repeating: -0.30), SIMD3(repeating: 0.30)) * (1 - 0.55 * g)
        let lift = raise[s]
        let cup = simd_normalize(SIMD3<Float>(s == 0 ? 0.25 : -0.25, 0.95, 0.12))          // 托腮时手指朝上
        var handDir = simd_normalize(simd_mix(hdir + SIMD3<Float>(0, -0.24 - 0.12 * g, 0) + lag, cup, SIMD3(repeating: lift)))
        let inn: Float = s == 0 ? 1 : -1
        handDir = simd_normalize(simd_mix(handDir, SIMD3<Float>(inn * 0.48, 0.80, 0.16), SIMD3(repeating: sip[s])))
        handDir = simd_normalize(simd_mix(handDir, simd_normalize(T - S) + SIMD3<Float>(inn * 0.05, 0, -0.16), SIMD3(repeating: hang[s])))
        var wrist = simd_mix(T - hdir * (0.07 + 0.055 * g) + SIMD3<Float>(0, 0.020 + 0.036 * g, 0), T - cup * 0.085, SIMD3(repeating: lift))
        wrist = simd_mix(wrist, T - handDir * 0.115, SIMD3(repeating: sip[s]))
        wrist = simd_mix(wrist, T - handDir * 0.07, SIMD3(repeating: hang[s]))
        let tile = T - SIMD3<Float>(0, 0.028 - 0.006, 0)            // 目标点比牌心高 2.8cm；指尖捏在牌心略偏上
        let hold = pinch[s] * (1 - lift)
        poseArm(s, S: S, a: a, b: b, wrist: wrist, handDir: handDir, lift: lift, fs: fs)
        if hold > 0.01 {
            for _ in 0..<2 {
                guard let p = pinchPoint(s) else { break }
                wrist += (tile - p) * hold
                poseArm(s, S: S, a: a, b: b, wrist: wrist, handDir: handDir, lift: lift, fs: fs)
            }
        }
    }

    private func poseArm(_ s: Int, S: SIMD3<Float>, a: Float, b: Float, wrist: SIMD3<Float>, handDir: SIMD3<Float>, lift: Float, fs: Float) {
        var d = simd_length(wrist - S)
        let u = d > 1e-4 ? (wrist - S) / d : SIMD3<Float>(0, -1, 0)
        d = max(abs(a - b) + 0.01, min(a + b - 0.005, d))
        let cosA = max(-1, min(1, (a * a + d * d - b * b) / (2 * a * d)))
        let sinA = sqrt(max(0, 1 - cosA * cosA))
        let sx: Float = s == 0 ? -1 : 1
        var p = SIMD3<Float>(sx * (1.0 - 0.5 * lift), -0.25 - 0.8 * lift + 0.12 * drift(20 + fs, 0.8), 0.55)
        p = simd_mix(p, SIMD3<Float>(sx * 0.42, -1.0, -0.10), SIMD3(repeating: sip[s]))
        p = simd_mix(p, SIMD3<Float>(sx * 0.10, 0, 1), SIMD3(repeating: hang[s]))
        p -= simd_dot(p, u) * u
        p = simd_normalize(p)
        let E = S + u * (a * cosA) + p * (a * sinA)
        aim(j.upper[s], child: j.fore[s], seatDir: E - S)
        aim(j.fore[s], child: j.hand[s], seatDir: (S + u * d) - E)
        if j.finger[s] >= 0 {
            aim(j.hand[s], child: j.finger[s], seatDir: handDir)
            // 翻腕让掌心朝下：前臂先转一半，手再补足，袖口不会拧成麻花
            for (joint, axis, share) in [(j.fore[s], (S + u * d) - E, Float(0.55)), (j.hand[s], handDir, Float(1))] {
                if joint == j.hand[s] { aim(joint, child: j.finger[s], seatDir: handDir) }
                rollPalm(s, joint: joint, axis: simd_normalize(axis), share: share)
            }
        }
    }
}

private extension SIMD4 where Scalar == Float { var xyz: SIMD3<Float> { [x, y, z] } }
