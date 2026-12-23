import RealityKit
import Combine
import SwiftUI
import UIKit
import MahjongCore

/// 场景里每个座位“看起来”的状态。由游戏事件一步步更新（联网后客户端也只靠事件）。
struct SeatModel {
    var hand: [Tile] = []
    var drawn: Tile?
    var melds: [Meld] = []
    var discards: [Tile] = []
    var flowers: [Tile] = []
    var winTiles: [Tile] = []
    var revealed = false
    /// 推倒但扣着（没胡的人不亮牌）。
    var folded = false
}

enum CameraMode: Int, CaseIterable, Identifiable {
    case seat, overhead, cinematic, free, lookUp
    /// 坐在自己位子上看（不画自己的头，名牌固定在屏幕边上）
    var isFirstPerson: Bool { self == .seat || self == .lookUp }
    static let menuOrder: [CameraMode] = [.seat, .lookUp, .overhead, .cinematic, .free]
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .seat: return "本家"
        case .overhead: return "俯视"
        case .cinematic: return "侧位"
        case .free: return "自由"
        case .lookUp: return "抬头（看得到牌友的脸）"
        }
    }
}

@MainActor
final class TableScene {
    let root = Entity()
    let animator = Animator()
    let factory = TileFactory()
    let camera = PerspectiveCamera()
    private(set) var room: RoomBuilder.Handles?

    private(set) var entities: [Int: Entity] = [:]
    private(set) var tiles: [Int: Tile] = [:]
    var dice: [Entity] = []
    private let tilesRoot = Entity()

    var seats = Array(repeating: SeatModel(), count: 4) { didSet { facesDirty = true } }
    var horses: [Tile] = [] { didSet { facesDirty = true } }
    var facesDirty = true
    private(set) var shownFaces: [Int: TileKind] = [:]
    var horseHits: Set<Int> = []
    var humanSeat = 0
    var selected: Int?
    var raised: Set<Int> = []
    var wildKind: TileKind?

    // 牌墙
    var wallTransforms: [Int: Transform] = [:]   // tile id -> 牌墙里的位置
    /// 河牌落下后的位置：真人随手一丢，落在哪就是哪，之后不再整理。
    var discardPlacement: [Int: Transform] = [:]
    private(set) var characters: [any TablePerson] = []
    /// 写实人物模型，男女相错：本家（粉发女）、王叔（西装男）、李姐（彩发女）、阿强（大胡子）
    /// 大胡子模型不放进公开仓库（来源授权不确定），没有这个文件时用自己生成的阿强
    static let hasBeard = Bundle.main.url(forResource: "seat3_beard", withExtension: "usdz", subdirectory: "Characters") != nil
        || Bundle.main.url(forResource: "seat3_beard", withExtension: "usdz") != nil
    static let characterResources = ["seat0_pink", "seat1_suit", "seat2_yuki", hasBeard ? "seat3_beard" : "seat3_qiang"]
    var showcaseOn = false
    var signs: [Int: ModelEntity] = [:]
    var cover = 2
    /// 休息区里喝茶的四个人（见 Lounge.swift）；打牌时是 nil。
    var lounge: Lounge?
    var fovGoal: Float = 48
    weak var view: StageView?
    // 手搓桌（见 HandWash.swift）
    private(set) var handTable = false
    var washing = false
    var washTouch: SIMD3<Float>?
    var washTouchAt: TimeInterval = -9
    var diceThrow: CheckedContinuation<SIMD2<Float>?, Never>?
    // 动作花样：每人每种动作一副“牌堆”，抽完再洗，不会连着重复（见 Choreography.swift）
    var decks: [String: [Int]] = [:]
    var lastPick: [String: Int] = [:]
    var drawnOnTop: Set<Int> = []            // 刚摸的牌横搁在手牌上面
    var sideways: Set<Int> = []              // 下一张要横着打（立直）
    var openIDs: Set<Int> = []               // 牌墙里翻开的指示牌
    let sticks = Entity()
    // 小动作：每个座位同一时间最多一个，正式动作一来就让路
    var gestures: [Task<Void, Never>?] = [nil, nil, nil, nil]
    var fiddled: [Set<Int>] = [[], [], [], []]           // 正被小动作挪动的牌，排版时先不管
    var lastAction: [TimeInterval] = [0, 0, 0, 0]
    var nextFidget: [TimeInterval] = [4, 6, 5, 7]
    var turnNow: Int?
    /// 环境光：房间的 HDR 全景。每个实体都要登记接收。
    private let iblSource = Entity()
    static let iblExponent: Float = 1.9

    func receiveLight(_ e: Entity) {
        guard room?.environment != nil else { return }
        e.components.set(ImageBasedLightReceiverComponent(imageBasedLight: iblSource))
        for c in e.children { receiveLight(c) }
    }

    // 相机
    private(set) var cameraMode: CameraMode = .seat
    var orbitYaw: Float = 0.5
    var orbitPitch: Float = 0.75
    var orbitDistance: Float = 1.4

    // MARK: - 搭建

    /// 镜头是按手机横屏（约 2.17:1）调的。屏幕没那么宽（iPad、折叠屏）就把视野放大，左右看到的跟手机一样多。
    func fitted(_ fov: Float) -> Float {
        let b = view?.bounds.size ?? .zero
        guard b.height > 1 else { return fov }
        let need = max(1, 2.0 / Float(b.width / b.height))
        return min(105, 2 * atan(tan(fov * .pi / 360) * pow(need, 0.86)) * 180 / .pi)
    }

    func setHomeMode() {
        cameraMode = .lookUp
        fovGoal = Lounge.wide.fov
    }

    /// 接到显示层上（见 Stage.swift）。
    func attach(to view: StageView) {
        root.addChild(tilesRoot)
        camera.camera.fieldOfViewInDegrees = 48
        camera.camera.near = 0.02
        camera.camera.far = 30
        root.addChild(camera)
        view.show(root, camera: camera)
        view.onFrame = { [weak self] dt in
            self?.animator.update(dt)
            self?.countFrame(dt)
        }
        applyCamera(.seat, animated: false)
    }

    // 调试：每 10 秒打印帧率、最慢一帧、人物计算耗时
    var logFrames = false
    private var frames = 0, frameTime = 0.0, worst = 0.0, bodyCost = 0.0, slow = 0
    private func countFrame(_ dt: TimeInterval) {
        guard logFrames else { return }
        frames += 1; frameTime += dt; worst = max(worst, dt)
        if dt > 1.0 / 45 { slow += 1 }
        if frameTime >= 10 {
            let heat = ["正常", "温热", "偏热", "过热"][min(3, ProcessInfo.processInfo.thermalState.rawValue)]
            debugLog(String(format: "MJ fps %.1f 画布 %.0fx%.0f worst %.0fms slow %d people %.2fms heat %@", Double(frames) / frameTime, view?.pixels.width ?? 0, view?.pixels.height ?? 0, worst * 1000, slow, bodyCost / Double(frames) * 1000, heat))
            frames = 0; frameTime = 0; worst = 0; bodyCost = 0; slow = 0
        }
    }

    /// 搭房间：贴图在后台画，实体在主线程建。
    func buildRoom() async {
        guard room == nil else { return }
        let handles = await RoomBuilder.build()
        room = handles
        if let env = handles.environment {
            iblSource.components.set(ImageBasedLightComponent(source: .single(env), intensityExponent: Self.iblExponent))
            root.addChild(iblSource)
        }
        root.addChild(handles.root)
        for _ in 0..<2 {
            let d = factory.makeDie()
            handles.diceAnchor.addChild(d)
            dice.append(d)
        }
        dice[0].position = [-0.014, 0.008, 0.004]
        dice[1].position = [0.014, 0.008, -0.004]

        // 四位牌友入座
        // 四个人同时加载
        let res = Self.characterResources
        async let r0 = RealCharacter.load(seat: 0, resource: res[0], parent: root)
        async let r1 = RealCharacter.load(seat: 1, resource: res[1], parent: root)
        async let r2 = RealCharacter.load(seat: 2, resource: res[2], parent: root)
        async let r3 = RealCharacter.load(seat: 3, resource: res[3], parent: root)
        let loaded = await [r0, r1, r2, r3]
        for s in 0..<4 {
            let fp = s == humanSeat && cameraMode.isFirstPerson
            if let real = loaded[s] {
                real.setFirstPerson(fp)
                characters.append(real)
            } else {
                characters.append(Character(seat: s, look: Character.looks[s], firstPerson: fp, parent: root))
            }
        }
        receiveLight(handles.root)
        root.addChild(sticks)
        setTable(hand: Pref.handWash)
        for c in characters { receiveLight(c.body) }
        var last = animator.time
        animator.every { [weak self] now in
            guard let self else { return false }
            let dt = Float(max(0.0, min(0.1, now - last)))
            last = now
            let t0 = self.logFrames ? CFAbsoluteTimeGetCurrent() : 0
            self.lounge?.before(dt)
            for c in self.characters { c.update(dt: dt) }
            self.lounge?.after()
            if self.logFrames { self.bodyCost += CFAbsoluteTimeGetCurrent() - t0 }
            let fov = self.camera.camera.fieldOfViewInDegrees, goal = self.fitted(self.fovGoal)
            if abs(fov - goal) > 0.02 { self.camera.camera.fieldOfViewInDegrees = fov + (goal - fov) * min(1, dt * 4.5) }
            self.refreshFaces()
            self.fidget(now)
            return true
        }
    }

    /// 换桌子。手搓桌没有骰子仓，骰子搁在桌面上。
    func setTable(hand: Bool) {
        guard let room else { return }
        handTable = hand
        RoomBuilder.use(room, hand: hand)
        for (i, d) in dice.enumerated() {
            d.setParent(hand ? root : room.diceAnchor)
            d.position = hand ? [Float(i) * 0.024 - 0.012, Dim.tableY + 0.008, 0.01 * Float(i)] : [i == 0 ? -0.014 : 0.014, 0.008, i == 0 ? 0.004 : -0.004]
        }
    }

    /// 为一套牌建实体（每种玩法的牌数不同）。
    func prepareTiles(_ allTiles: [Tile]) async {
        await factory.prepareFaces(kinds: Array(Set(allTiles.map(\.kind))))
        // 上一桌（或者主页）的牌还在动画里：停掉，座位清空，不然会去挪新牌
        for s in 0..<4 where s < characters.count { settle(s) }
        seats = Array(repeating: SeatModel(), count: 4)
        for e in entities.values { animator.stop(e); e.removeFromParent() }
        entities = [:]
        tiles = [:]
        shownFaces = [:]
        facesDirty = true
        for t in allTiles {
            let e = factory.makeTile(t)
            e.position = [0, Dim.tableY - 0.2, 0]
            receiveLight(e)
            tilesRoot.addChild(e)
            entities[t.id] = e
            tiles[t.id] = t
        }
    }

    // MARK: - 联机：牌面是服务器一张张告诉我们的

    /// 新一局：所有牌都不知道是什么。
    func forgetFaces() {
        for id in tiles.keys { tiles[id] = Tile(id: id, kind: .hidden) }
        facesDirty = true
    }
    func learn(_ known: [Tile]) {
        guard !known.isEmpty else { return }
        for t in known { tiles[t.id] = t }
        func fix(_ t: Tile) -> Tile { tiles[t.id] ?? t }
        for s in 0..<4 {
            seats[s].hand = seats[s].hand.map(fix)
            seats[s].drawn = seats[s].drawn.map(fix)
        }
        facesDirty = true
    }
    /// 断线重连：直接把整桌摆成现在的样子。
    /// 点到了哪张牌：从屏幕射一条线，看穿过谁的盒子，取最近的。
    func tile(at p: CGPoint) -> Int? {
        guard let ray = view?.ray(at: p) else { return nil }
        let mine = seats[humanSeat].hand + (seats[humanSeat].drawn.map { [$0] } ?? [])
        var best: (Int, Float)?
        for t in mine {
            guard let e = entities[t.id], e.isEnabled else { continue }
            let o = e.convert(position: ray.origin, from: nil), d = e.convert(direction: ray.direction, from: nil), b = e.visualBounds(relativeTo: e)
            // 稍微放大一点，好点
            let lo = (b.min - 0.0015 - o) / d, hi = (b.max + 0.0015 - o) / d
            let near = simd_reduce_max(simd_min(lo, hi)), far = simd_reduce_min(simd_max(lo, hi))
            if near <= far, far > 0, near < best?.1 ?? .infinity { best = (t.id, near) }
        }
        return best?.0
    }

    func restore(_ t: TableSnapshot) {
        for s in 0..<4 { settle(s) }
        seats = Array(repeating: SeatModel(), count: 4)
        for e in entities.values { animator.stop(e) }
        drawnOnTop = []; sideways = []; horses = []; horseHits = []; selected = nil; raised = []; discardPlacement = [:]
        for c in Array(sticks.children) { c.removeFromParent() }
        forgetFaces()
        buildWall(tiles: t.start.wallTiles, dealer: t.start.dealer, dice: t.start.dice)
        let left = Set(t.wallLeft)
        for x in t.start.wallTiles {
            guard let e = entities[x.id], var tr = wallTransforms[x.id] else { continue }
            if !left.contains(x.id) { tr.translation.y = Dim.tableY - 0.2 }
            e.transform = tr
        }
        var known: [Tile] = t.indicators
        for m in t.seats {
            known += m.hand; known += m.discards; known += m.flowers; known += m.winTiles
            if let d = m.drawn { known.append(d) }
            for x in m.melds { known += x.tiles }
        }
        learn(known.filter { !$0.kind.isHidden })
        openIDs = Set(t.indicators.map(\.id))
        for x in t.indicators { if let e = entities[x.id], let w = wallTransforms[x.id] { e.transform = Transform(rotation: w.rotation * Self.faceDown.inverse * Self.faceUp, translation: w.translation) } }
        for (s, m) in t.seats.enumerated() {
            var x = SeatModel()
            x.hand = m.hand; x.drawn = m.drawn; x.melds = m.melds; x.flowers = m.flowers; x.winTiles = m.winTiles
            for (k, d) in m.discards.enumerated() { discardPlacement[d.id] = placeDiscard(seat: s, index: k) }
            x.discards = m.discards
            seats[s] = x
            for (id, tr) in targets(for: s) { entities[id]?.transform = tr }
        }
        wildKind = t.wildKind
        applyCamera(cameraMode)
    }

    // MARK: - 谁能看见哪张牌

    /// 只有公开的牌和本家手牌才有牌面；别家暗牌、牌墙、暗杠都是空白的，换任何视角也看不到。
    private func refreshFaces() {
        guard facesDirty else { return }
        facesDirty = false
        var show = Set(horses.map(\.id)).union(openIDs)
        for (s, m) in seats.enumerated() {
            let open = m.discards + m.flowers + m.winTiles + m.melds.filter { !$0.isConcealed || s == humanSeat }.flatMap(\.tiles)
                + ((m.revealed && !m.folded) || s == humanSeat ? m.hand + (m.drawn.map { [$0] } ?? []) : [])
            show.formUnion(open.map(\.id))
            if m.revealed && !m.folded { show.formUnion(m.melds.flatMap { $0.tiles.map(\.id) }) }
        }
        // 连牌面一起比：联机时同一个编号换一局就是另一张牌
        var now: [Int: TileKind] = [:]
        for id in show { if let k = tiles[id]?.kind, !k.isHidden { now[id] = k } }
        for id in Set(now.keys).union(shownFaces.keys) where now[id] != shownFaces[id] {
            if let e = entities[id] { factory.setFace(e, now[id]) }
        }
        shownFaces = now
    }

    // MARK: - 坐标换算

    static func seatRotation(_ seat: Int) -> simd_quatf {
        simd_quatf(angle: Float(seat) * .pi / 2, axis: [0, 1, 0])
    }

    /// 座位局部坐标（座位在 +z，面向桌心 -z；y 从台呢表面算起）→ 世界变换。
    func world(_ seat: Int, _ local: SIMD3<Float>, _ rot: simd_quatf) -> Transform {
        let q = Self.seatRotation(seat)
        var t = Transform()
        t.translation = q.act(local) + [0, Dim.tableY, 0]
        t.rotation = q * rot
        return t
    }

    static let faceUp = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
    static let faceDown = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
    static let upright = simd_quatf(angle: 0, axis: [1, 0, 0])
    static let humanLean = simd_quatf(angle: -0.30, axis: [1, 0, 0])

    /// 每张牌固定的一点点随机歪斜，让桌面不像电脑排版那么整齐。
    func jitter(_ id: Int) -> (dx: Float, dz: Float, yaw: Float) {
        var h = UInt32(truncatingIfNeeded: id &* 2654435761)
        h ^= h >> 15
        let a = Float(h & 0xFF) / 255 - 0.5
        let b = Float((h >> 8) & 0xFF) / 255 - 0.5
        let c = Float((h >> 16) & 0xFF) / 255 - 0.5
        return (a * 0.0016, b * 0.0016, c * 0.05)
    }

    // MARK: - 牌墙

    /// 按骰子点数开门：从庄家起逆时针数到第 n 家，从他牌墙右端数 n 墩处开始摸。
    /// 调试：牌墙应该只从头尾两端变少，返回中间不该缺的位置。
    func wallHoles() -> [Int] {
        let here = wallOrder.map { id -> Bool in
            guard let e = entities[id], let w = wallTransforms[id] else { return false }
            return simd_length(e.position - w.translation) < 0.012
        }
        guard let a = here.firstIndex(of: true), let z = here.lastIndex(of: true) else { return [] }
        return (a...z).filter { !here[$0] && $0 > a + 1 && $0 < z - 2 }
    }
    private(set) var wallOrder: [Int] = []

    func buildWall(tiles wallTiles: [Tile], dealer: Int, dice: [Int]) {
        wallOrder = wallTiles.map(\.id)
        let S = (wallTiles.count + 1) / 2
        let sideOrder = [0, 3, 2, 1]   // 摸牌方向（顺时针）经过的座位顺序
        var counts = [Int](repeating: S / 4, count: 4)
        for i in 0..<(S % 4) { counts[i] += 1 }
        var sideStart = [Int](repeating: 0, count: 4)
        var acc = 0
        for (i, side) in sideOrder.enumerated() {
            sideStart[side] = acc
            acc += counts[i]
        }
        let n = dice.reduce(0, +)
        let owner = (dealer + n - 1) % 4
        let breakSlot = sideStart[owner] + n

        wallTransforms = [:]
        for (i, t) in wallTiles.enumerated() {
            let stack = i / 2
            let level = i % 2   // 0 = 上层
            let slot = (breakSlot + stack) % S
            var side = 0, j = 0
            for (k, s) in sideOrder.enumerated() where slot >= sideStart[s] && slot < sideStart[s] + counts[k] {
                side = s; j = slot - sideStart[s]
            }
            let len = Float(counts[sideOrder.firstIndex(of: side)!]) * Dim.tileW
            let x = len / 2 - (Float(j) + 0.5) * Dim.tileW - 0.012
            let y = level == 0 ? Dim.tileD * 1.5 : Dim.tileD * 0.5
            wallTransforms[t.id] = world(side, [x, y + 0.0003, 0.300], Self.faceDown)
        }
    }

    // MARK: - 布局

    /// 计算某座位所有牌应在的位置。
    func targets(for seat: Int) -> [Int: Transform] {
        var out: [Int: Transform] = [:]
        let m = seats[seat]
        let W = Dim.tileW, H = Dim.tileH, D = Dim.tileD
        let isHuman = seat == humanSeat

        // 副露：从右往左（本家往里收一点，免得出画面）
        var cursor: Float = isHuman ? 0.365 : 0.415
        let meldZ: Float = isHuman ? 0.372 : 0.388
        for meld in m.melds {
            let ts = meld.tiles
            let isKong = meld.kind.isKong
            let row = isKong ? Array(ts.prefix(3)) : ts
            let width = Float(row.count) * W
            for (k, t) in row.enumerated() {
                let x = cursor - width + (Float(k) + 0.5) * W
                let rot = meld.isConcealed ? Self.faceDown : Self.faceUp
                out[t.id] = world(seat, [x, D / 2 + 0.0003, meldZ], rot)
            }
            if isKong, ts.count == 4 {
                let x = cursor - width / 2
                let rot = meld.isConcealed && !isHuman ? Self.faceDown : Self.faceUp
                out[ts[3].id] = world(seat, [x, D * 1.5 + 0.0006, meldZ], rot)
            }
            cursor -= width + 0.008
        }

        // 手牌
        let handZ: Float = isHuman ? 0.405 : 0.392
        let rot: simd_quatf = m.revealed ? (m.folded ? Self.faceDown : Self.faceUp) : (isHuman ? Self.humanLean : Self.upright)
        let y: Float = m.revealed ? D / 2 + 0.0003 : H / 2 + 0.0004
        var x: Float = -0.31 + W / 2
        for t in m.hand {
            var yy = y
            var zz = handZ
            if isHuman && !m.revealed && (t.id == selected || raised.contains(t.id)) {
                yy += 0.014
                zz -= 0.004
            }
            out[t.id] = world(seat, [x, yy, m.revealed ? 0.39 : zz], rot)
            x += W
        }
        if let d = m.drawn {
            x += W * 0.45
            var yy = y
            var zz = handZ
            if isHuman && !m.revealed && (d.id == selected || raised.contains(d.id)) { yy += 0.014; zz -= 0.004 }
            if drawnOnTop.contains(d.id), !m.revealed {          // 有人习惯把刚摸的牌横搁在手牌上面
                out[d.id] = world(seat, [x - W * 3.2, H + D / 2 + 0.001, zz], simd_quatf(angle: .pi / 2, axis: [0, 1, 0]) * Self.faceDown)
            } else {
                out[d.id] = world(seat, [x, yy, m.revealed ? 0.39 : zz], rot)
            }
            x += W
        }
        // 胡的牌（血战到底：横放在手牌右边）
        if !m.winTiles.isEmpty {
            x += W * 0.5
            for t in m.winTiles {
                out[t.id] = world(seat, [x, D / 2 + 0.0003, 0.39], Self.faceUp * simd_quatf(angle: .pi / 2, axis: [0, 0, 1]))
                x += H
            }
        }

        // 河牌：落下时定好的位置（见 placeDiscard）
        for (k, t) in m.discards.enumerated() {
            if let p = discardPlacement[t.id] {
                out[t.id] = p
            } else {
                let row = min(k / 6, 3)
                let col = k - row * 6
                out[t.id] = world(seat, [-2.5 * W + Float(col) * W, D / 2 + 0.0003, 0.112 + Float(row) * H], Self.faceUp)
            }
        }

        // 花牌：排在自己手牌前面，一排放不下就叠上去（放在左手边会压到邻家的碰杠）
        for (k, t) in m.flowers.enumerated() {
            let px = -0.295 + Float(k % 9) * W * 0.99
            let py = D / 2 + Float(k / 9) * D + 0.0003
            out[t.id] = world(seat, [px, py, isHuman ? 0.350 : 0.346], Self.faceUp)
        }
        return out
    }

    /// 把某个座位的牌移动到应在的位置。
    func layout(_ seat: Int, duration: TimeInterval = 0.22, arc: Float = 0, skip: Set<Int> = []) {
        for (id, tr) in targets(for: seat) where !skip.contains(id) && !fiddled[seat].contains(id) {
            guard let e = entities[id] else { continue }
            if distance(e.transform, tr) > 0.0002 {
                animator.launch(e, to: tr, duration: duration, arc: arc, ease: .easeInOut)
            }
        }
    }

    func distance(_ a: Transform, _ b: Transform) -> Float {
        simd_length(a.translation - b.translation) + abs(1 - abs(simd_dot(a.rotation.vector, b.rotation.vector)))
    }

    func layoutAll(duration: TimeInterval = 0.25) {
        for s in 0..<4 { layout(s, duration: duration) }
    }

    // MARK: - 开局动画

    /// 收牌入机 → 洗牌 → 从桌面升起四道牌墙。
    func playShuffleAndBuild(wallTiles: [Tile], dealer: Int, dice values: [Int]) async {
        drawnOnTop = []; sideways = []; openIDs = []
        for c in Array(sticks.children) { c.removeFromParent() }
        if handTable { await handShuffleAndBuild(wallTiles: wallTiles, dealer: dealer, dice: values); return }
        let onTable = entities.values.filter { $0.position.y > Dim.tableY - 0.05 }
        if !onTable.isEmpty {
            SoundEngine.shared.play(.pushTiles)
            for e in onTable {
                var t = e.transform
                t.translation = [t.translation.x * 0.25, Dim.tableY - 0.06, t.translation.z * 0.25]
                animator.launch(e, to: t, duration: 0.55, ease: .easeInOut)
            }
            await animator.wait(0.6)
        }
        for s in 0..<4 { settle(s) }
        seats = Array(repeating: SeatModel(), count: 4)
        discardPlacement = [:]
        horses = []
        horseHits = []
        selected = nil
        raised = []
        buildWall(tiles: wallTiles, dealer: dealer, dice: values)
        SoundEngine.shared.play(.machine)
        // 先藏在台面下
        for t in wallTiles {
            guard let e = entities[t.id], var tr = wallTransforms[t.id] else { continue }
            tr.translation.y -= 0.06
            e.transform = tr
        }
        await animator.wait(1.0)
        // 四道墙依次升起
        for (i, t) in wallTiles.enumerated() {
            guard let e = entities[t.id], let tr = wallTransforms[t.id] else { continue }
            let delay = Double(i / 2 % 18) * 0.012 + Double(i % 2) * 0.05
            animator.launch(e, to: tr, duration: 0.7, ease: .easeOut, delay: delay)
        }
        await animator.wait(1.05)
    }

    func setWinds(dealer: Int) {
        guard let room else { return }
        let names = ["东", "南", "西", "北"]
        for s in 0..<4 {
            let w = (s - dealer + 4) % 4
            let img = ProceduralTextures.label(names[w], size: CGSize(width: 96, height: 96), fontSize: 70,
                                                 color: w == 0 ? UIColor(red: 1, green: 0.35, blue: 0.25, alpha: 1) : UIColor(white: 0.9, alpha: 1),
                                                 background: UIColor(white: 0.06, alpha: 1))
            if let tex = ProceduralTextures.texture(img) {
                var m = UnlitMaterial()
                m.color = .init(tint: .white, texture: .init(tex))
                room.windLabels[s].model?.materials = [m]
            }
        }
    }

    func setTurn(_ seat: Int?) {
        turnNow = seat
        guard let room else { return }
        for (s, l) in room.turnLights.enumerated() {
            let on = s == seat
            var m = UnlitMaterial(color: on ? UIColor(red: 1.0, green: 0.62, blue: 0.15, alpha: 1)
                                             : UIColor(red: 0.22, green: 0.10, blue: 0.03, alpha: 1))
            m.blending = .opaque
            l.model?.materials = [m]
        }
    }

    /// 掷骰：镜头推近骰仓，庄家伸手按骰子键，骰子在罩子里翻滚停下，镜头再收回。
    func rollDice(_ values: [Int], dealer: Int = 0, byHand flick: SIMD2<Float>? = nil) async {
        if handTable { await throwDice(values, dealer: dealer, flick: flick); return }
        let saved = cameraMode
        let top = Dim.tableY
        animator.launch(camera, to: Self.look(from: [0.05, top + 0.16, 0.24], at: [0, top + 0.01, -0.01]),
                        duration: 0.9, ease: .easeInOut)
        if characters.count == 4 {
            let c = characters[dealer]
            settle(dealer)
            let button = c.world([0.0, top + 0.022, 0.07])
            c.lookTarget = button
            await animator.move(c.effectors[1], to: Transform(translation: button + [0, 0.02, 0]), duration: 0.55, arc: 0.04, ease: .reach)
            await animator.move(c.effectors[1], to: Transform(translation: button), duration: 0.12, ease: .easeOut)
            SoundEngine.shared.play(.button, seat: dealer)
            animator.launch(c.effectors[1], to: Transform(translation: c.restPoint(1)), duration: 0.6, delay: 0.1)
            c.lookTarget = [0, top, 0]
        } else {
            await animator.wait(0.6)
        }
        SoundEngine.shared.play(.dice)
        let start = animator.time
        let duration: TimeInterval = 1.6
        let spins: [SIMD3<Float>] = [simd_normalize([0.7, 1, 0.3]), simd_normalize([-0.4, 0.8, 0.9])]
        let finals = values.enumerated().map { i, v in TileFactory.dieRotation(showing: v, yaw: Float.random(in: 0...6.28)) }
        let restPos: [SIMD3<Float>] = [[Float.random(in: -0.02 ... -0.008), 0.008, Float.random(in: -0.01...0.012)],
                                       [Float.random(in: 0.008...0.02), 0.008, Float.random(in: -0.012...0.01)]]
        var done = false
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            animator.every { [weak self] now in
                guard let self, !done else { return false }
                let t = Float((now - start) / duration)
                for (i, d) in self.dice.enumerated() {
                    if t >= 1 {
                        d.position = restPos[i]
                        d.orientation = finals[i]
                        continue
                    }
                    let decay = (1 - t) * (1 - t)
                    let hop = abs(sin(t * 22 + Float(i))) * 0.018 * decay
                    let ang = t * 9 + Float(i) * 2
                    let r: Float = 0.016 * decay + 0.002
                    d.position = restPos[i] + [cos(ang) * r, hop, sin(ang) * r]
                    let spin = simd_quatf(angle: (1 - decay) * 40 + Float(i), axis: spins[i])
                    let blend = max(0, (t - 0.75) / 0.25)
                    d.orientation = simd_slerp(spin, finals[i], blend)
                }
                if t >= 1 {
                    done = true
                    cont.resume()
                    return false
                }
                return true
            }
        }
        await animator.wait(0.9)       // 让人看清点数
        for c in characters { c.lookTarget = nil }
        await animator.move(camera, to: cameraTransform(saved), duration: 0.9, ease: .easeInOut)
    }

    // MARK: - 出牌落点（动作在 Choreography.swift）

    /// 真人出牌：在河里大致的位置随手一丢，会歪、会偏、偶尔斜得厉害，但不会压在别的牌上。
    func placeDiscard(seat: Int, index k: Int) -> Transform {
        let W = Dim.tileW, H = Dim.tileH, D = Dim.tileD
        let row = min(k / 6, 3)
        let col = k - row * 6
        var x = -2.6 * W + Float(col) * W * 1.14 + Float.random(in: -0.006...0.006)
        var z = 0.142 + Float(row) * H * 1.12 + Float.random(in: -0.007...0.009)
        var yaw = Float.random(in: -0.16...0.16)
        if Int.random(in: 0..<10) == 0 { yaw += Float.random(in: 0.15...0.35) * (Bool.random() ? 1 : -1) }
        // 推开重叠：和桌上已有的河牌保持距离
        let q = Self.seatRotation(seat)
        // 对方的牌相对我是横着还是竖着，决定两张牌各方向至少要隔多远
        let others = discardPlacement.values.map { t -> (p: SIMD3<Float>, gap: SIMD2<Float>) in
            let side = (q.inverse * t.rotation).act([1, 0, 0])
            let crossed = abs(side.x) < 0.7
            return (q.inverse.act(t.translation - [0, Dim.tableY, 0]),
                    crossed ? SIMD2((W + H) / 2 + 0.003, (W + H) / 2 + 0.003) : SIMD2(W + 0.003, H + 0.003))
        }
        for _ in 0..<30 {
            var moved = false
            for o in others {
                let dx = x - o.p.x, dz = z - o.p.z
                let px = o.gap.x - abs(dx), pz = o.gap.y - abs(dz)
                if px > 0.0005 && pz > 0.0005 {
                    if px < pz { x += (dx >= 0 ? 1 : -1) * px } else { z += (dz >= 0 ? 1 : -1) * pz }
                    moved = true
                }
            }
            // 别撞到中控台
            let r = sqrt(x * x + z * z)
            if r < 0.118 { x *= 0.118 / r; z *= 0.118 / r; moved = true }
            if !moved { break }
        }
        return world(seat, [x, D / 2 + 0.0003, z], simd_quatf(angle: yaw, axis: [0, 1, 0]) * Self.faceUp)
    }

    /// 一局结束：胡的人和要验牌的人摊开，其余的人把牌扣着推倒，不给看。
    func revealAll(hands: [[Tile]], show: Set<Int>) {
        for s in 0..<4 where !seats[s].revealed {
            seats[s].folded = !show.contains(s) && s != humanSeat
            settle(s)
            seats[s].hand = hands[s].sortedForHand(wildcard: wildKind)
            seats[s].drawn = nil
            seats[s].revealed = true
            layout(s, duration: 0.4)
        }
    }

    // MARK: - 选牌

    func select(_ id: Int?) {
        selected = id
        layout(humanSeat, duration: 0.12)
    }

    func setRaised(_ ids: Set<Int>) {
        raised = ids
        layout(humanSeat, duration: 0.12)
    }


    func isInHumanHand(_ id: Int) -> Bool {
        let m = seats[humanSeat]
        return !m.revealed && (m.hand.contains { $0.id == id } || m.drawn?.id == id)
    }

    // MARK: - 相机

    /// 别家手牌立在离桌心 39 厘米处、背朝桌心。镜头横向不超过 34 厘米，就永远在牌的背面这一侧。
    static let peek: Float = 0.34

    func cameraTransform(_ mode: CameraMode) -> Transform {
        if let d = Self.debugCamera { fovGoal = d.1; return d.0 }
        let top = Dim.tableY
        // 屏幕偏方或竖着时上下看得更多：镜头抬起来一点，多出来的给上面，别看到自己的身子
        let more = (fitted(mode == .lookUp ? 64 : 48) - (mode == .lookUp ? 64 : 48)) * .pi / 180 / 2 * 0.80
        func tall(_ t: Transform) -> Transform { var x = t; x.rotation = t.rotation * simd_quatf(angle: more, axis: [1, 0, 0]); return x }
        switch mode {
        case .seat:
            return tall(Self.look(from: [0, top + 0.37, 0.67], at: [0, top - 0.01, 0.10]))
        case .lookUp:
            return tall(Self.look(from: [0, top + 0.54, 0.72], at: [0, top - 0.005, -0.20]))
        case .overhead:
            return Self.look(from: [0, top + 1.16, 0.30], at: [0, top, 0.02])
        case .cinematic:
            return Self.look(from: [0.33, top + 0.62, 0.66], at: [-0.10, top, -0.04])
        case .free:
            let p = SIMD3<Float>(sin(orbitYaw) * cos(orbitPitch), sin(orbitPitch), cos(orbitYaw) * cos(orbitPitch)) * orbitDistance
            // 只能在自己这边和桌子正上方转，绕不到别人的牌前面去
            let eye = simd_clamp(p + [0, top, 0], [-Self.peek, top + 0.25, -Self.peek], [Self.peek, 2.6, 0.72])
            return Self.look(from: eye, at: [0, top, 0])
        }
    }

    /// 牌友胸前在屏幕上的位置（0...1），名牌贴在那里，不挡脸。第一人称时返回 nil。
    func badgeAnchor(_ seat: Int, aspect: Float) -> SIMD2<Float>? {
        guard !cameraMode.isFirstPerson || Self.debugCamera != nil else { return nil }
        return project(Self.seatRotation(seat).act([0, 0.90, 0.70]), aspect: aspect)
    }

    /// 世界坐标 → 屏幕（0...1）。
    func project(_ p: SIMD3<Float>, aspect: Float) -> SIMD2<Float>? {
        let v = camera.transform.matrix.inverse * SIMD4(p, 1)
        guard v.z < -0.05 else { return nil }
        let f = 1 / tan(camera.camera.fieldOfViewInDegrees * .pi / 360)
        return SIMD2(0.5 + 0.5 * f * v.x / -v.z / aspect, 0.5 - 0.5 * f * v.y / -v.z)
    }

    /// 调试：MJ_CAM 固定镜头（只在模拟器里有效）。
    static var debugCamera: (Transform, Float)? {
        #if targetEnvironment(simulator)
        if let v = ProcessInfo.processInfo.environment["MJ_CAM"]?.split(separator: ",").compactMap({ Float($0) }), v.count == 7 {
            return (look(from: [v[0], v[1], v[2]], at: [v[3], v[4], v[5]]), v[6])
        }
        #endif
        return nil
    }

    static func look(from eye: SIMD3<Float>, at target: SIMD3<Float>) -> Transform {
        let f = simd_normalize(target - eye)
        let z = -f
        let x = simd_normalize(simd_cross([0, 1, 0], z))
        let y = simd_cross(z, x)
        var t = Transform()
        t.translation = eye
        t.rotation = simd_quatf(simd_float3x3(x, y, z))
        return t
    }

    func applyCamera(_ mode: CameraMode, animated: Bool = true) {
        if mode == .free && cameraMode != .free {
            // 从当前位置平滑切到自由视角
            let p = camera.position - [0, Dim.tableY, 0]
            orbitDistance = max(0.6, min(3.0, simd_length(p)))
            orbitPitch = asin(max(-1, min(1, p.y / orbitDistance)))
            orbitYaw = atan2(p.x, p.z)
        }
        cameraMode = mode
        if humanSeat < characters.count {          // 牌局里哪个视角都不画自己的头，免得挡牌；镜头从远处过来时，快到了才藏
            let me = characters[humanSeat], eye: SIMD3<Float> = [0, Dim.tableY + 0.45, 0.76]
            if !animated || Self.seatRotation(humanSeat).inverse.act(camera.position).z < 0.95 { me.setFirstPerson(true) } else {
                let end = animator.time + 1.0
                animator.every { [weak self] now in
                    guard let self, !self.showcaseOn else { return false }
                    guard simd_length(self.camera.position - eye) < 0.36 || now > end else { return true }
                    me.setFirstPerson(true)
                    return false
                }
            }
        }
        fovGoal = mode == .overhead ? 50 : mode == .lookUp ? 64 : 48
        let tr = cameraTransform(mode)
        if animated {
            animator.launch(camera, to: tr, duration: 0.9, ease: .easeInOut)
        } else {
            camera.transform = tr
        }
    }

    func refit() {
        guard !showcaseOn, !washing else { return }
        applyCamera(cameraMode)
    }

    func orbit(dx: Float, dy: Float) {
        guard cameraMode == .free else { return }
        orbitYaw -= dx * 0.006
        orbitPitch = max(0.15, min(1.45, orbitPitch + dy * 0.005))
        camera.transform = cameraTransform(.free)
    }

    func zoom(_ factor: Float) {
        guard cameraMode == .free else { return }
        orbitDistance = max(0.55, min(2.7, orbitDistance / factor))
        camera.transform = cameraTransform(.free)
    }
}
