import RealityKit
import MahjongCore

/// 一张牌的几何。u 大于 1.5 的点是绿料（见 TileFactory.place）。
struct TileForm: Sendable { var pos, nor: [SIMD3<Float>]; var uv: [SIMD2<Float>]; var idx: [UInt32] }

/// 静止的牌一小块一小块合起来画：一段牌墙、一副手牌、一家的河牌各算一块。哪张要动，那一块当场拆回单张。
/// 一桌一百多张牌大多数时候都不动，逐张交给系统画，光“交代”就要占掉每帧两成的处理器时间。
@MainActor
final class TileBatches {
    struct Rest { var at: SIMD3<Float>; var q: simd_quatf; var s: Float; var frames = 0; var chunk: Int? }
    private final class Chunk { let entity: ModelEntity, ids: [Int], spot: Int; init(_ e: ModelEntity, _ i: [Int], _ s: Int) { entity = e; ids = i; spot = s } }

    let root = Entity()
    private var rest: [Int: Rest] = [:], chunks: [Int: Chunk] = [:]
    private var serial = 0, tick = 0, busy = false, epoch = 0
    /// 合好的牌（给点牌用：单张已经藏起来了）。
    private(set) var merged = 0

    /// 全部拆开、忘掉（换一副牌时）。
    func reset() {
        epoch += 1
        for c in chunks.values { c.entity.removeFromParent() }
        chunks = [:]; rest = [:]; merged = 0
    }
    /// 牌面变了：所在的那块作废。
    func touch(_ id: Int, _ entities: [Int: Entity]) { if let c = rest[id]?.chunk { split(c, entities) }; rest[id]?.frames = 0 }

    private func split(_ k: Int, _ entities: [Int: Entity]) {
        guard let c = chunks.removeValue(forKey: k) else { return }
        for id in c.ids { entities[id]?.isEnabled = true; rest[id]?.chunk = nil }
        merged -= c.ids.count
        c.entity.removeFromParent()
    }

    /// 桌上哪一块地方：哪一家那边、离桌心多远、左中右哪一段。
    private static func spot(_ p: SIMD3<Float>) -> Int {
        let side = abs(p.x) > abs(p.z) ? (p.x > 0 ? 1 : 3) : (p.z > 0 ? 0 : 2), out = max(abs(p.x), abs(p.z)), along = side % 2 == 0 ? p.x : p.z
        let ring = out > 0.345 ? 2 : out > 0.262 ? 1 : 0
        return side * 100 + ring * 10 + (ring == 1 ? Int((along + 0.36) / 0.18) : along > 0.12 ? 1 : 0)
    }

    /// 每帧画之前调用。make = 把这几张牌做成一块网格要的材料。
    func gather(_ entities: [Int: Entity], material: any Material, light: @escaping (Entity) -> Void, look: (Int) -> (shape: TileForm, uv: [SIMD2<Float>])) {
        tick &+= 1
        for (id, e) in entities {
            let t = e.transform
            if let r = rest[id], simd_distance_squared(r.at, t.translation) < 1e-10, abs(r.s - t.scale.x) < 1e-5, abs(simd_dot(r.q.vector, t.rotation.vector)) > 0.9999995 {
                rest[id]!.frames = min(1000, r.frames + 1)
                if r.frames == 12, t.translation.y < 0.6 { e.isEnabled = false }          // 没用到的牌藏在桌面下，干脆不画
            } else {
                if let c = rest[id]?.chunk { split(c, entities) }
                if !e.isEnabled { e.isEnabled = true }
                rest[id] = Rest(at: t.translation, q: t.rotation, s: t.scale.x)
            }
        }
        guard tick % 12 == 0, !busy else { return }
        // 找一块最值得合的：停稳半秒以上、还散着的牌最多
        var loose: [Int: [Int]] = [:], all: [Int: [Int]] = [:], waiting = Set<Int>()
        for (id, r) in rest where r.at.y > 0.6 {
            let s = Self.spot(r.at)
            if r.frames < 30 { waiting.insert(s); continue }
            all[s, default: []].append(id)
            if r.chunk == nil { loose[s, default: []].append(id) }
        }
        guard let pick = loose.filter({ $0.value.count >= 3 && !waiting.contains($0.key) }).max(by: { $0.value.count < $1.value.count }) else { return }
        let ids = all[pick.key]!.sorted(), now = epoch
        var P: [SIMD3<Float>] = [], N: [SIMD3<Float>] = [], T: [SIMD3<Float>] = [], B: [SIMD3<Float>] = [], U: [SIMD2<Float>] = [], I: [UInt32] = []
        for id in ids {
            let r = rest[id]!, l = look(id), base = UInt32(P.count), tx = r.q.act([1, 0, 0]), ty = r.q.act([0, 1, 0])
            for p in l.shape.pos { P.append(r.q.act(p * r.s) + r.at); T.append(tx); B.append(ty) }
            for n in l.shape.nor { N.append(r.q.act(n)) }
            U += l.uv; for i in l.shape.idx { I.append(base + i) }
        }
        var d = MeshDescriptor(name: "tiles")
        d.positions = .init(P); d.normals = .init(N); d.tangents = .init(T); d.bitangents = .init(B); d.textureCoordinates = .init(U); d.primitives = .triangles(I)
        let at = Dictionary(uniqueKeysWithValues: ids.map { ($0, rest[$0]!) })
        busy = true
        Task { [weak self] in
            let mesh = try? await MeshResource(from: [d])
            guard let self else { return }
            self.busy = false
            // 做网格这一会儿里有牌动过、换了一副牌，就不要了
            guard let mesh, now == self.epoch, ids.allSatisfy({ id in self.rest[id].map { $0.frames >= 30 && simd_distance_squared($0.at, at[id]!.at) < 1e-10 } ?? false }) else { return }
            for id in ids { if let c = self.rest[id]?.chunk { self.split(c, entities) } }
            let e = ModelEntity(mesh: mesh, materials: [material])
            e.components.set(GroundingShadowComponent(castsShadow: true))
            light(e)
            self.root.addChild(e)
            self.serial += 1
            self.chunks[self.serial] = Chunk(e, ids, pick.key)
            for id in ids { self.rest[id]!.chunk = self.serial; entities[id]?.isEnabled = false }
            self.merged += ids.count
        }
    }
    /// 桌面上每张牌现在占着的地方。停着的用记下来的，正在动的读最新位置。
    func boxes(_ entities: [Int: Entity]) -> [TileBox] {
        var out: [TileBox] = []
        out.reserveCapacity(rest.count)
        let half = SIMD3<Float>(Dim.tileW, Dim.tileH, Dim.tileD) / 2
        for (id, r) in rest where r.at.y > 0.6 || r.frames < 2 {
            if r.frames < 2, let t = entities[id]?.transform { if t.translation.y > 0.74 { out.append(TileBox(c: t.translation, q: t.rotation, h: half * t.scale.x)) } }
            else if r.at.y > 0.74 { out.append(TileBox(c: r.at, q: r.q, h: half * r.s)) }
        }
        return out
    }
    var count: Int { chunks.count }
}
