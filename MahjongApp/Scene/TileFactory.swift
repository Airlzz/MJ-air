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
/// 一张牌 = 一个网格 + 两种材质（面、背）；没亮出来的牌，面用空白材质。
@MainActor
final class TileFactory {
    private var faceMaterials: [Int: PhysicallyBasedMaterial] = [:]
    private let mesh: MeshResource
    let blank: PhysicallyBasedMaterial
    private let back: PhysicallyBasedMaterial

    private static func jade() -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(red: 0.665, green: 0.665, blue: 0.65, alpha: 1))
        m.roughness = .init(floatLiteral: 0.30)
        m.metallic = .init(floatLiteral: 0)
        m.specular = .init(floatLiteral: 0.30)
        m.clearcoat = .init(floatLiteral: 0.35)
        m.clearcoatRoughness = .init(floatLiteral: 0.16)
        return m
    }

    init() {
        blank = Self.jade()
        var b = PhysicallyBasedMaterial()                       // 半透明感的翠绿树脂
        b.baseColor = .init(tint: UIColor(red: 0.070, green: 0.330, blue: 0.065, alpha: 1))
        b.roughness = .init(floatLiteral: 0.22)
        b.specular = .init(floatLiteral: 0.45)
        b.clearcoat = .init(floatLiteral: 0.7)
        b.clearcoatRoughness = .init(floatLiteral: 0.10)
        back = b
        mesh = Self.tileMesh(size: [Dim.tileW - 0.0002, Dim.tileH - 0.0002, Dim.tileD - 0.0002], radius: 0.0034)
    }

    /// 圆角长方体，前六成是白料、后四成是绿料（两个材质槽）。正面和四周用平面投影贴牌面图（边缘都是白的）。
    private static func tileMesh(size: SIMD3<Float>, radius r: Float) -> MeshResource {
        let half = size / 2, inner = half - SIMD3(repeating: r)
        let arc = 5
        func ticks(_ h: Float) -> [Float] {
            let lo = (0...arc).map { -h + r - r * tan(Float(arc - $0) / Float(arc) * .pi / 4) }
            return lo + lo.reversed().map { -$0 }
        }
        let split = -half.z + size.z * 0.40                    // 两种料的接缝
        var part: [UInt32] = []
        var pos: [SIMD3<Float>] = [], nor: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], idx: [UInt32] = []
        for axis in 0..<3 {
            for sgn in [Float(-1), 1] {
                let u = (axis + 1) % 3, v = (axis + 2) % 3
                var tu = ticks(half[u]), tv = ticks(half[v])
                if u == 2 { tu.insert(contentsOf: [split, split], at: tu.count / 2) }
                if v == 2 { tv.insert(contentsOf: [split, split], at: tv.count / 2) }
                let base = UInt32(pos.count)
                for b in tv {
                    for a in tu {
                        var p = SIMD3<Float>.zero
                        p[axis] = half[axis] * sgn; p[u] = a; p[v] = b
                        let core = simd_clamp(p, -inner, inner)
                        let n = simd_normalize(p - core)
                        let q = core + n * r
                        pos.append(q); nor.append(n)
                        uv.append(axis == 2 && sgn < 0 ? [0.02, 0.02] : [q.x / size.x + 0.5, q.y / size.y + 0.5])
                    }
                }
                let w = UInt32(tu.count)
                for j in 0..<UInt32(tv.count - 1) {
                    for i in 0..<(w - 1) {
                        let a = base + j * w + i, b = a + 1, c = a + w, d = c + 1
                        let z = (pos[Int(a)].z + pos[Int(d)].z) / 2
                        let g: UInt32 = axis == 2 ? (sgn < 0 ? 1 : 0) : (z < split ? 1 : 0)
                        part += [g, g]
                        idx += sgn > 0 ? [a, b, d, a, d, c] : [a, d, b, a, c, d]
                    }
                }
            }
        }
        var d = MeshDescriptor(name: "tile")
        d.positions = .init(pos); d.normals = .init(nor); d.textureCoordinates = .init(uv); d.primitives = .triangles(idx)
        d.materials = .perFace(part)
        return (try? MeshResource.generate(from: [d])) ?? .generateBox(size: size, cornerRadius: r)
    }

    /// 预先读入要用的牌面贴图。
    func prepareFaces(kinds: [TileKind]) async {
        for k in kinds where faceMaterials[k.index] == nil {
            let name = TileFaceRenderer.fileName(k)
            var m = Self.jade()
            m.clearcoat = .init(floatLiteral: 0.08)
            if let u = TileFaceRenderer.url(name, "jpg"), let t = try? await TextureResource(contentsOf: u, options: .init(semantic: .color)) {
                m.baseColor = .init(tint: UIColor(white: 0.70, alpha: 1), texture: .init(t))
            }
            if let u = TileFaceRenderer.url(name + "_n", "png"), let t = try? await TextureResource(contentsOf: u, options: .init(semantic: .normal)) {
                m.normal = .init(texture: .init(t))
            }
            faceMaterials[k.index] = m
        }
    }

    func makeTile(_ tile: Tile) -> ModelEntity {
        let e = ModelEntity(mesh: mesh, materials: [blank, back])
        e.name = "tile-\(tile.id)"
        e.components.set(GroundingShadowComponent(castsShadow: true))
        e.components.set(CollisionComponent(shapes: [.generateBox(width: Dim.tileW, height: Dim.tileH, depth: Dim.tileD)]))
        e.components.set(InputTargetComponent())
        return e
    }

    /// 亮出 / 藏起牌面。藏起来的牌没有任何牌面信息，从哪个角度看都是白的。
    func setFace(_ e: Entity, _ kind: TileKind?) {
        (e as? ModelEntity)?.model?.materials = [kind.flatMap { faceMaterials[$0.index] } ?? blank, back]
    }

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
