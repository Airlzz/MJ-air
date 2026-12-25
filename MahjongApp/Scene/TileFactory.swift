import RealityKit
import UIKit
import MahjongCore

/// 实体牌尺寸（米）：30 × 40 × 21 mm，接近棋牌室自动麻将机用的 44 号牌比例。
enum Dim {
    static let tileW: Float = 0.030
    static let tileH: Float = 0.040
    static let tileD: Float = 0.0225
    /// 桌面（台呢）高度
    static let tableY: Float = 0.76
    static let feltHalf: Float = 0.43
}

/// 牌的外观：白面绿背双色料，圆润倒角，字刻进去再填漆。
/// 所有牌面拼在一张图集里，全部牌共用一种材质；没亮出来的牌用空白格。静止的牌由 TileBatch 合成一块画。
@MainActor
final class TileFactory {
    /// 亮着牌面的牌离得近，边角做细一点；牌墙里扣着的用省面数的，远看一样。
    private let fine, plain: TileForm
    private var meshes: [Int: MeshResource] = [:]
    private(set) var material = PhysicallyBasedMaterial()
    let batches = TileBatches()
    private var cells: [Int: Int] = [:]                 // 牌 → 图集第几格
    private var faces: [Int: TileKind] = [:]            // 每张牌现在亮的是什么

    private static let cols = 8, rows = 6, side = 2048
    private static let blankCell = 0, backCell = 1

    init() {
        let size = SIMD3<Float>(Dim.tileW - 0.0002, Dim.tileH - 0.0002, Dim.tileD - 0.0002)
        fine = Self.tileShape(size: size, radius: 0.0034, arc: 3)
        plain = Self.tileShape(size: size, radius: 0.0034, arc: 2)
    }

    /// 圆角长方体，前六成是白料、后四成是绿料。正面和四周用平面投影贴牌面图（边缘都是白的）；绿料的 u 加 2 作记号。
    private static func tileShape(size: SIMD3<Float>, radius r: Float, arc: Int) -> TileForm {
        let half = size / 2, inner = half - SIMD3(repeating: r)
        func ticks(_ h: Float) -> [Float] {
            let lo = (0...arc).map { -h + r - r * tan(Float(arc - $0) / Float(arc) * .pi / 4) }
            return lo + lo.reversed().map { -$0 }
        }
        let split = -half.z + size.z * 0.40                    // 两种料的接缝
        var out = TileForm(pos: [], nor: [], uv: [], idx: [])
        for axis in 0..<3 {
            for sgn in [Float(-1), 1] {
                let u = (axis + 1) % 3, v = (axis + 2) % 3
                var tu = ticks(half[u]), tv = ticks(half[v])
                if u == 2 { tu.insert(contentsOf: [split, split], at: tu.count / 2) }
                if v == 2 { tv.insert(contentsOf: [split, split], at: tv.count / 2) }
                let base = UInt32(out.pos.count)
                for (j, b) in tv.enumerated() {
                    for (i, a) in tu.enumerated() {
                        var p = SIMD3<Float>.zero
                        p[axis] = half[axis] * sgn; p[u] = a; p[v] = b
                        let core = simd_clamp(p, -inner, inner), n = simd_normalize(p - core), q = core + n * r
                        out.pos.append(q); out.nor.append(n)
                        // 接缝处上下两排点重合，一排算绿、一排算白，颜色才不会串
                        let green = axis == 2 ? sgn < 0 : u == 2 ? i < tu.count / 2 : j < tv.count / 2
                        out.uv.append(green ? [2.5, 0.5] : [q.x / size.x + 0.5, q.y / size.y + 0.5])
                    }
                }
                let w = UInt32(tu.count)
                for j in 0..<UInt32(tv.count - 1) {
                    for i in 0..<(w - 1) {
                        if u == 2 && i == w / 2 - 1 || v == 2 && Int(j) == tv.count / 2 - 1 { continue }          // 重合的那条缝不用画
                        let a = base + j * w + i, b = a + 1, c = a + w, d = c + 1
                        out.idx += sgn > 0 ? [a, b, d, a, d, c] : [a, d, b, a, c, d]
                    }
                }
            }
        }
        return out
    }

    /// 牌面坐标 → 图集坐标。
    private static func place(_ uv: SIMD2<Float>, _ cell: Int) -> SIMD2<Float> {
        let c = uv.x > 1.5 ? backCell : cell, q = uv.x > 1.5 ? SIMD2<Float>(0.5, 0.5) : simd_clamp(uv, SIMD2(repeating: 0.012), SIMD2(repeating: 0.988))
        return [(Float(c % cols) + q.x) / Float(cols), 1 - (Float(c / cols) + 1 - q.y) / Float(rows)]
    }
    private func cell(_ kind: TileKind?) -> Int { kind.flatMap { cells[$0.index] } ?? Self.blankCell }

    private func mesh(_ kind: TileKind?) -> MeshResource {
        let key = kind?.index ?? -1
        if let m = meshes[key] { return m }
        let s = kind == nil ? plain : fine, c = cell(kind)
        var d = MeshDescriptor(name: "tile")
        d.positions = .init(s.pos); d.normals = .init(s.nor); d.textureCoordinates = .init(s.uv.map { Self.place($0, c) }); d.primitives = .triangles(s.idx)
        d.tangents = .init(s.pos.map { _ in [1, 0, 0] }); d.bitangents = .init(s.pos.map { _ in [0, 1, 0] })
        let m = (try? MeshResource.generate(from: [d])) ?? .generateBox(width: Dim.tileW, height: Dim.tileH, depth: Dim.tileD, cornerRadius: 0.0034)
        meshes[key] = m
        return m
    }

    /// 把要用的牌面拼成图集。换玩法时牌种不一样，重拼一次。
    func prepareFaces(kinds: [TileKind]) async {
        let want = kinds.filter { !$0.isHidden }.sorted { $0.index < $1.index }
if !cells.isEmpty, want.allSatisfy({ cells[$0.index] != nil }) { return }
        cells = Dictionary(uniqueKeysWithValues: want.prefix(Self.cols * Self.rows - 2).enumerated().map { ($1.index, $0 + 2) })
        let names = want.map { (cells[$0.index] ?? 0, TileFaceRenderer.fileName($0)) }
        let (color, bump, gloss) = await Task.detached(priority: .userInitiated) { Self.atlas(names) }.value
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(white: 0.70, alpha: 1))
        if let color, let t = try? await TextureResource(image: color, options: .init(semantic: .color)) { m.baseColor.texture = .init(t) }
        if let bump, let t = try? await TextureResource(image: bump, options: .init(semantic: .normal)) { m.normal = .init(texture: .init(t)) }
        m.roughness = .init(floatLiteral: 0.27)
        m.metallic = .init(floatLiteral: 0)
        m.specular = .init(floatLiteral: 0.33)
        m.clearcoat = .init(floatLiteral: 0.7)
        if let gloss, let t = try? await TextureResource(image: gloss, options: .init(semantic: .raw)) { m.clearcoat = .init(scale: 1, texture: .init(t)) }
        m.clearcoatRoughness = .init(floatLiteral: 0.13)
        material = m
        meshes = [:]; spread = [:]
    }

    nonisolated private static func atlas(_ list: [(Int, String)]) -> (CGImage?, CGImage?, CGImage?) {
        let n = 2048, c = 8, r = 6
        func canvas(_ size: Int, _ raw: Bool) -> CGContext? {
            CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: raw ? CGColorSpaceCreateDeviceRGB() : CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        }
        func rect(_ k: Int, _ size: Int) -> CGRect {
            let w = CGFloat(size) / CGFloat(c), h = CGFloat(size) / CGFloat(r)
            return CGRect(x: CGFloat(k % c) * w, y: CGFloat(size) - CGFloat(k / c + 1) * h, width: w, height: h)
        }
        func load(_ name: String, _ ext: String) -> CGImage? { TileFaceRenderer.url(name, ext).flatMap { UIImage(contentsOfFile: $0.path)?.cgImage } }
        guard let a = canvas(n, false), let b = canvas(n, true), let g = canvas(64 * 2, true) else { return (nil, nil, nil) }
        a.interpolationQuality = .high; b.interpolationQuality = .high
        a.setFillColor(CGColor(srgbRed: 0.949, green: 0.949, blue: 0.928, alpha: 1)); a.fill(CGRect(x: 0, y: 0, width: n, height: n))          // 象牙白
        a.setFillColor(CGColor(srgbRed: 0.117, green: 0.483, blue: 0.110, alpha: 1)); a.fill(rect(1, n))                                       // 翠绿背面
        b.setFillColor(red: 0.5, green: 0.5, blue: 1, alpha: 1); b.fill(CGRect(x: 0, y: 0, width: n, height: n))
        g.setFillColor(red: 0.16, green: 0.16, blue: 0.16, alpha: 1); g.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
        g.setFillColor(red: 0.7, green: 0.7, blue: 0.7, alpha: 1); g.fill(rect(1, 128))
        for (k, name) in list where k > 1 {
            if let i = load(name, "jpg") { a.draw(i, in: rect(k, n)) }
            if let i = load(name + "_n", "png") { b.draw(i, in: rect(k, n)) }
        }
        return (a.makeImage(), b.makeImage(), g.makeImage())
    }

    func makeTile(_ tile: Tile) -> ModelEntity {
        let e = ModelEntity(mesh: mesh(nil), materials: [material])
        e.name = "tile-\(tile.id)"
        e.components.set(GroundingShadowComponent(castsShadow: true))
        return e
    }

    /// 亮出 / 藏起牌面。藏起来的牌没有任何牌面信息，从哪个角度看都是白的。
    func setFace(_ e: Entity, id: Int, _ kind: TileKind?, all: [Int: Entity]) {
        faces[id] = kind
        batches.touch(id, all)
        (e as? ModelEntity)?.model = ModelComponent(mesh: mesh(kind), materials: [material])
    }
    private var spread: [Int: [SIMD2<Float>]] = [:]
    /// 每帧画之前：动了的拆出来单独画，停稳的合起来。
    func gather(_ entities: [Int: Entity], light: @escaping (Entity) -> Void) {
        batches.gather(entities, material: material, light: light) { id in
            let k = faces[id], s = k == nil ? plain : fine, key = k?.index ?? -1
            if spread[key] == nil { let c = cell(k); spread[key] = s.uv.map { Self.place($0, c) } }
            return (s, spread[key]!)
        }
    }
    func forget() { faces = [:]; batches.reset() }

    /// 骰子：白色圆角方块 + 凹点（一点、四点为红色，中国传统骰子）。
    func makeDie() -> Entity {
        let s: Float = 0.016
        let root = Entity()
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(white: 0.97, alpha: 1))
        m.roughness = .init(floatLiteral: 0.25)
        m.clearcoat = .init(floatLiteral: 0.8)
        let cube = ModelEntity(mesh: .generateBox(size: s, cornerRadius: 0.0028), materials: [m])
        root.addChild(cube)

        var black = PhysicallyBasedMaterial()
        black.baseColor = .init(tint: UIColor(white: 0.08, alpha: 1))
        black.roughness = .init(floatLiteral: 0.4)
        var red = PhysicallyBasedMaterial()
        red.baseColor = .init(tint: UIColor(red: 0.8, green: 0.06, blue: 0.08, alpha: 1))
        red.roughness = .init(floatLiteral: 0.4)
        let pipSmall = MeshResource.generateSphere(radius: 0.0015)
        let pipBig = MeshResource.generateSphere(radius: 0.0032)

        // 面朝向：+y=1, -y=6, +z=2, -z=5, +x=3, -x=4（对面相加为 7）
        let faces: [(Int, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            (1, [0, 1, 0], [1, 0, 0], [0, 0, 1]),
            (6, [0, -1, 0], [1, 0, 0], [0, 0, 1]),
            (2, [0, 0, 1], [1, 0, 0], [0, 1, 0]),
            (5, [0, 0, -1], [1, 0, 0], [0, 1, 0]),
            (3, [1, 0, 0], [0, 0, 1], [0, 1, 0]),
            (4, [-1, 0, 0], [0, 0, 1], [0, 1, 0]),
        ]
        let g: Float = s * 0.26
        let layouts: [Int: [SIMD2<Float>]] = [
            1: [[0, 0]],
            2: [[-g, -g], [g, g]],
            3: [[-g, -g], [0, 0], [g, g]],
            4: [[-g, -g], [g, -g], [-g, g], [g, g]],
            5: [[-g, -g], [g, -g], [0, 0], [-g, g], [g, g]],
            6: [[-g, -g], [-g, 0], [-g, g], [g, -g], [g, 0], [g, g]],
        ]
        for (v, n, a, b) in faces {
            for p in layouts[v]! {
                let isRed = v == 1 || v == 4
                let pip = ModelEntity(mesh: v == 1 ? pipBig : pipSmall, materials: [isRed ? red : black])
                pip.position = n * (s / 2 - 0.0009) + a * p.x + b * p.y
                pip.scale = [1, 1, 1]
                root.addChild(pip)
            }
        }
        return root
    }

    /// 让骰子某一点朝上的旋转。
    nonisolated static func dieRotation(showing value: Int, yaw: Float) -> simd_quatf {
        let normals: [Int: SIMD3<Float>] = [1: [0, 1, 0], 6: [0, -1, 0], 2: [0, 0, 1], 5: [0, 0, -1], 3: [1, 0, 0], 4: [-1, 0, 0]]
        let n = normals[value] ?? [0, 1, 0]
        let up = SIMD3<Float>(0, 1, 0)
        let q: simd_quatf
        if simd_dot(n, up) > 0.999 { q = simd_quatf(angle: 0, axis: up) }
        else if simd_dot(n, up) < -0.999 { q = simd_quatf(angle: .pi, axis: [1, 0, 0]) }
        else { q = simd_quatf(from: n, to: up) }
        return simd_quatf(angle: yaw, axis: up) * q
    }
}
