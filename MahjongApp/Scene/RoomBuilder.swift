import RealityKit
import UIKit
import ImageIO

/// 棋牌室。房间本体由 Blender 建模并用光线追踪把光影烘焙进贴图（见 Tools/room），这里只负责加载；
/// 牌桌、杯子和中控台实时打光，因为牌和手会在上面投影。
@MainActor
enum RoomBuilder {

    struct Handles {
        let root: Entity
        let turnLights: [ModelEntity]      // 中控台上四个方向的指示灯
        let windLabels: [ModelEntity]      // 中控台上的 东南西北
        let diceAnchor: Entity             // 骰子仓中心
        let environment: EnvironmentResource?
        let console: Entity                // 自动桌的中控台整体
        let handTable: Entity              // 手搓用的折叠木桌和圆凳
        let parts: [String: [Part]]        // 会动的家具（Tools/room/split.py 拆出来的），连同地上的倒影
    }

    struct Part {
        let entity: Entity
        /// 倒影挂在上下翻转的节点下，位移要相对它算。
        let frame: Entity
        let base: simd_float4x4
    }
    /// 挪家具：先绕自己的中心转，再平移。
    static func move(_ parts: [Part], by d: SIMD3<Float>, turn: Float = 0, around c: SIMD3<Float> = .zero) {
        let q = simd_quatf(angle: turn, axis: [0, 1, 0])
        let m = Transform(rotation: q, translation: d + c - q.act(c)).matrix
        for p in parts { p.entity.setTransformMatrix(m * p.base, relativeTo: p.frame) }
    }
    private static func collect(_ e: Entity, frame: Entity, into out: inout [String: [Part]]) {
        let n = e.name.components(separatedBy: "__")
        if n.count == 3 {
            out[(n[0] == "ht" ? "stool-" : "") + n[2], default: []].append(Part(entity: e, frame: frame, base: e.transformMatrix(relativeTo: frame)))
            return
        }
        for c in e.children { collect(c, frame: c.scale.y < 0 ? c : frame, into: &out) }
    }

    // MARK: 资源

    private static func url(_ name: String, _ ext: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: ext) ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Room")
    }

    private static func texture(_ name: String, _ ext: String = "jpg", _ semantic: TextureResource.Semantic = .color) async -> TextureResource? {
        guard let u = url(name, ext) else { return nil }
        return try? await TextureResource(contentsOf: u, options: .init(semantic: semantic))
    }

    /// 房间的环境光（从牌桌上方渲染的一圈 HDR）：牌面、漆面和皮肤的反光都来自它。
    private static func loadEnvironment() async -> EnvironmentResource? {
        guard let u = url("room_env", "hdr"),
              let src = CGImageSourceCreateWithURL(u as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldAllowFloat: true] as CFDictionary) else { return nil }
        return try? await EnvironmentResource(equirectangular: img)
    }

    // MARK: 材质

    static func pbr(_ color: UIColor, roughness: Float, metallic: Float = 0, clearcoat: Float = 0) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: color)
        m.roughness = .init(floatLiteral: roughness)
        m.metallic = .init(floatLiteral: metallic)
        if clearcoat > 0 {
            m.clearcoat = .init(floatLiteral: clearcoat)
            m.clearcoatRoughness = .init(floatLiteral: 0.1)
        }
        return m
    }

    /// 烘焙好的表面：颜色和光影都在自发光贴图里，只额外叠一层镜面反光。
    private static func baked(_ tex: TextureResource, roughness: Float) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: .black)
        m.emissiveColor = .init(color: .black, texture: .init(tex))
        m.emissiveIntensity = bakedIntensity
        m.roughness = .init(floatLiteral: roughness)
        m.specular = .init(floatLiteral: roughness > 0.8 ? 0.05 : 0.35)
        m.metallic = .init(floatLiteral: 0)
        m.faceCulling = .none              // 叶子、窗帘是单层面片
        return m
    }
    /// 墙、柜子、窗帘这些不反光的：光影全在贴图里，直接照贴图显示，不再逐像素重算一遍灯光。
    /// （以前整间房都按实时打光算，占了显卡四成的电。）
    private static func painted(_ tex: TextureResource) -> UnlitMaterial {
        var m = UnlitMaterial(applyPostProcessToneMap: true)
        let k = CGFloat(pow(bakedIntensity, 1 / 2.4)) * 1.055 - 0.055          // 亮度倍数换成颜色值
        let c = CGColor(colorSpace: CGColorSpace(name: CGColorSpace.extendedSRGB)!, components: [k, k, k, 1])!
        m.color = .init(tint: UIColor(cgColor: c), texture: .init(tex))
        m.faceCulling = .none
        return m
    }
    /// 不往桌上投影子：房间的影子早就烘焙好了。
    private static func noShadow(_ e: Entity) {
        if e.components.has(ModelComponent.self), !e.components.has(GroundingShadowComponent.self) { e.components.set(DynamicLightShadowComponent(castsShadow: false)) }
        for c in e.children { noShadow(c) }
    }
    static let shellName = "room-shell"
    static let bakedIntensity: Float = 2.35

    private static func live(_ kind: String) -> PhysicallyBasedMaterial {
        switch kind {
        case "rim":
            return pbr(UIColor(red: 0.60, green: 0.565, blue: 0.54, alpha: 1), roughness: 0.36, metallic: 0.35, clearcoat: 0.25)   // 香槟灰包边
        case "shell": return pbr(UIColor(red: 0.055, green: 0.05, blue: 0.052, alpha: 1), roughness: 0.34, clearcoat: 0.4)
        case "gold": return pbr(UIColor(red: 0.83, green: 0.64, blue: 0.33, alpha: 1), roughness: 0.28, metallic: 1)
        case "bronze": return pbr(UIColor(red: 0.50, green: 0.36, blue: 0.27, alpha: 1), roughness: 0.3, metallic: 1)
        case "steel": return pbr(UIColor(white: 0.78, alpha: 1), roughness: 0.24, metallic: 1)
        case "black": return pbr(UIColor(white: 0.035, alpha: 1), roughness: 0.32, clearcoat: 0.5)
        case "porc": return pbr(UIColor(red: 0.93, green: 0.93, blue: 0.91, alpha: 1), roughness: 0.18, clearcoat: 1)
        case "blue": return pbr(UIColor(red: 0.12, green: 0.22, blue: 0.50, alpha: 1), roughness: 0.2, clearcoat: 1)
        case "leaf":
            var m = pbr(UIColor(red: 0.20, green: 0.29, blue: 0.08, alpha: 1), roughness: 0.6)
            m.faceCulling = .none
            return m
        case "tea":
            var m = pbr(UIColor(red: 0.60, green: 0.52, blue: 0.12, alpha: 1), roughness: 0.05)
            m.blending = .transparent(opacity: .init(floatLiteral: 0.62))
            return m
        case "glass":
            var m = pbr(UIColor(red: 0.93, green: 0.98, blue: 0.97, alpha: 1), roughness: 0.03)
            m.blending = .transparent(opacity: .init(floatLiteral: 0.16))
            return m
        default: return pbr(.gray, roughness: 0.5)
        }
    }

    // MARK: 搭建

    static func build() async -> Handles {
        let root = Entity()
        root.name = "room"

        let groups = ["floor", "shell", "furn", "chairs", "props"], t0 = CFAbsoluteTimeGetCurrent()
        func lap(_ n: String) { debugLog(String(format: "MJ 房间 %@ %.2f", n, CFAbsoluteTimeGetCurrent() - t0)) }
        async let envTask = loadEnvironment()
        async let feltTask = texture("felt")
        async let feltNormalTask = texture("felt_n", "png", .normal)
        var textures: [String: TextureResource] = [:]
        for g in groups { textures[g] = await texture("room_\(g)") }
        lap("贴图")

        /// 网格按名字“组__类别”配材质。
        func assign(_ e: Entity, _ inherited: String) {
            let name = e.name.contains("__") ? e.name : inherited
            if var mc = e.components[ModelComponent.self] {
                let parts = name.components(separatedBy: "__")
                let group = parts.first ?? "", cls = parts.count > 1 ? parts[1] : ""
                var m: PhysicallyBasedMaterial, flat: UnlitMaterial?
                if group == "rt" {
                    m = live(cls)
                    e.components.set(GroundingShadowComponent(castsShadow: true))
                } else if cls == "brass" {
                    m = live("gold")
                } else if cls == "steel" || cls == "bronze" {
                    m = live(cls)
                } else if let t = textures[group] {
                    m = baked(t, roughness: (Float(cls.dropFirst()) ?? 60) / 100)
                    if group != "floor", group != "chairs", (Float(cls.dropFirst()) ?? 60) >= 45 { flat = painted(t) }
                    if group == "floor" {
                        m.roughness = .init(floatLiteral: 0.10)
                        m.blending = .transparent(opacity: .init(floatLiteral: 0.80))
                    }
                } else {
                    m = pbr(.darkGray, roughness: 0.8)
                }
                mc.materials = mc.materials.map { _ -> any Material in if let flat { return flat }; return m }
                e.components.set(mc)
            }
            for c in e.children { assign(c, name) }
        }
        for file in ["room", "table"] {
            guard let u = url(file, "usdc"), let e = try? await Entity(contentsOf: u) else {
                print("缺少房间模型 \(file).usdc")
                continue
            }
            assign(e, "")
            if file == "room" { e.name = shellName }        // 主页的摄影棚里要把房间收起来，只留牌桌
            root.addChild(e)
            addReflection(of: e, to: root)
        }

        lap("模型")
        // 台呢
        let top = Dim.tableY
        var felt = pbr(.white, roughness: 0.97)
        if let t = await feltTask { felt.baseColor = .init(tint: UIColor(white: 0.88, alpha: 1), texture: .init(t)) }
        if let n = await feltNormalTask { felt.normal = .init(texture: .init(n)) }
        felt.specular = .init(floatLiteral: 0.15)
        felt.textureCoordinateTransform = .init(scale: [3, 3])
        let cloth = ModelEntity(mesh: .generatePlane(width: Dim.feltHalf * 2, depth: Dim.feltHalf * 2), materials: [felt])
        cloth.position = [0, top, 0]
        root.addChild(cloth)

        let consoleRoot = Entity()
        root.addChild(consoleRoot)
        let console = buildConsole(top: top, parent: consoleRoot)
        let hand = await buildHandTable()
        lap("木桌")
        root.addChild(hand)
        addReflection(of: hand, to: hand)

        // 大圆灯的直射光（投出牌和手的影子）；其余光照都来自环境图
        let spot = Entity()
        spot.components.set(SpotLightComponent(color: UIColor(red: 1, green: 0.97, blue: 0.93, alpha: 1),
                                               intensity: 9000, innerAngleInDegrees: 40,
                                               outerAngleInDegrees: 70, attenuationRadius: 9))
        // 不开灯自带的影子：手和牌的影子由 GroundingShadowComponent 画，开着等于画两遍，显卡要多干一倍的活
        spot.look(at: [0, top, 0], from: [0.05, 2.80, 0.08], relativeTo: nil)
        root.addChild(spot)

        noShadow(root)
        var parts: [String: [Part]] = [:]
        collect(root, frame: root, into: &parts)
        let sky = await envTask
        lap("环境光")
        return Handles(root: root, turnLights: console.lights, windLabels: console.labels, diceAnchor: console.dice,
                       environment: sky, console: consoleRoot, handTable: hand, parts: parts)
    }

    /// 折叠木桌（Tools/room/handtable.py 建模）。
    private static func buildHandTable() async -> Entity {
        guard let u = url("handtable", "usdc"), let e = try? await Entity(contentsOf: u) else { return Entity() }
        func wood(_ n: String, _ rough: Float) async -> PhysicallyBasedMaterial {
            var m = pbr(UIColor(white: 0.80, alpha: 1), roughness: rough, clearcoat: 0.35)
            if let t = await texture(n) { m.baseColor = .init(tint: UIColor(white: 0.80, alpha: 1), texture: .init(t)) }
            m.textureCoordinateTransform = .init(scale: [1.6, 1.6])
            return m
        }
        let mats: [String: PhysicallyBasedMaterial] = [
            "oak": await wood("ht_oak", 0.42), "walnut": await wood("ht_walnut", 0.34),
            "steel": live("steel"), "black": live("black"), "ink": pbr(UIColor(white: 0.03, alpha: 1), roughness: 0.6),
            "under": pbr(UIColor(red: 0.12, green: 0.08, blue: 0.05, alpha: 1), roughness: 0.8),
            "rubber": pbr(UIColor(red: 0.42, green: 0.05, blue: 0.05, alpha: 1), roughness: 0.55), "rubberk": pbr(UIColor(white: 0.03, alpha: 1), roughness: 0.6),
        ]
        func assign(_ x: Entity, _ inherited: String) {
            let n = x.name.hasPrefix("ht__") ? x.name : inherited
            if var mc = x.components[ModelComponent.self] {
                let m = mats[n.components(separatedBy: "__").dropFirst().first?.components(separatedBy: "_").first ?? ""] ?? pbr(.brown, roughness: 0.5)
                mc.materials = mc.materials.map { _ in m }
                x.components.set(mc)
                x.components.set(GroundingShadowComponent(castsShadow: true))
            }
            for c in x.children { assign(c, n) }
        }
        assign(e, "")
        let holder = Entity()
        holder.addChild(e)
        return holder
    }

    /// 换桌子：自动机桌（中控台 + 老板椅），或者手搓木桌（圆凳）。
    static func use(_ h: Handles, hand: Bool) {
        h.console.isEnabled = !hand
        h.handTable.isEnabled = hand
        func walk(_ e: Entity) {
            if ["rt__rim", "rt__shell", "rt__gold"].contains(where: e.name.hasPrefix) || e.name.hasPrefix("chairs__") { e.isEnabled = !hand }
            e.children.forEach(walk)
        }
        walk(h.root)
    }

    /// 抛光地砖的倒影：把房间上下翻转一份放到地面以下，地砖做成略微透光，就能看见清晰的倒影。
    private static func addReflection(of e: Entity, to root: Entity) {
        let mirror = e.clone(recursive: true)
        func strip(_ x: Entity) {
            for c in Array(x.children) {
                if c.name.hasPrefix("floor") { c.removeFromParent(); continue }
                c.components.remove(GroundingShadowComponent.self)
                strip(c)
            }
        }
        strip(mirror)
        let holder = Entity()
        holder.name = shellName
        holder.scale = [1, -1, 1]
        holder.addChild(mirror)
        root.addChild(holder)
    }

    /// 中控台：骰子仓 + 方位字 + 指示灯 + 按键。
    private static func buildConsole(top: Float, parent: Entity) -> (lights: [ModelEntity], labels: [ModelEntity], dice: Entity) {
        let r: Float = 0.078
        func disc(_ h: Float, _ radius: Float, _ m: PhysicallyBasedMaterial, y: Float) {
            let e = ModelEntity(mesh: .generateCylinder(height: h, radius: radius), materials: [m])
            e.position = [0, y, 0]
            parent.addChild(e)
        }
        disc(0.010, r, pbr(UIColor(white: 0.045, alpha: 1), roughness: 0.22, clearcoat: 1), y: top + 0.005)
        disc(0.002, r - 0.004, pbr(UIColor(white: 0.08, alpha: 1), roughness: 0.35), y: top + 0.011)
        disc(0.0035, 0.056, live("gold"), y: top + 0.0125)
        disc(0.0040, 0.0535, pbr(UIColor(red: 0.05, green: 0.16, blue: 0.12, alpha: 1), roughness: 0.8), y: top + 0.0126)

        let dice = Entity()
        dice.position = [0, top + 0.0145, 0]
        parent.addChild(dice)
        var glass = pbr(.white, roughness: 0.02)
        glass.blending = .transparent(opacity: .init(floatLiteral: 0.10))
        let dome = ModelEntity(mesh: .generateSphere(radius: 0.052), materials: [glass])
        dome.position = [0, top + 0.014, 0]
        dome.scale = [1, 0.62, 1]
        parent.addChild(dome)

        var lights: [ModelEntity] = [], labels: [ModelEntity] = []
        for s in 0..<4 {
            let holder = Entity()
            holder.orientation = simd_quatf(angle: Float(s) * .pi / 2, axis: [0, 1, 0])
            parent.addChild(holder)
            let light = ModelEntity(mesh: .generateBox(width: 0.046, height: 0.003, depth: 0.006, cornerRadius: 0.0015),
                                    materials: [UnlitMaterial(color: UIColor(red: 0.25, green: 0.12, blue: 0.02, alpha: 1))])
            light.position = [0, top + 0.0125, r - 0.009]
            holder.addChild(light)
            lights.append(light)
            let label = ModelEntity(mesh: .generatePlane(width: 0.021, depth: 0.021, cornerRadius: 0.004), materials: [UnlitMaterial(color: .white)])
            label.position = [0, top + 0.0012, r + 0.0125]
            holder.addChild(label)
            labels.append(label)
        }
        return (lights, labels, dice)
    }
}
