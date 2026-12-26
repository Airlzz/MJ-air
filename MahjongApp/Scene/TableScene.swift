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
    /// 这种玩法：胡了先不推牌；暗杠亮最上面一张。
    var quietWins = false, showsKong = false
    var humanSeat = 0
    var selected: Int?
    var raised: Set<Int> = []
    var wildKind: TileKind?

    // 牌墙
    var wallTransforms: [Int: Transform] = [:]   // tile id -> 牌墙里的位置
    /// 河牌落下后的位置：真人随手一丢，落在哪就是哪，之后不再整理。
    var discardPlacement: [Int: Transform] = [:]
    private(set) var characters: [any TablePerson] = []
    /// 每个座位现在的样子。单机是自己选的，联机时别人的由他们发过来。
    private(set) var looks = (0..<4).map(Cast.look)
    var showcaseOn = false
    var signs: [Int: ModelEntity] = [:]
    var cover = 2
    /// 休息区里喝茶的四个人（见 Lounge.swift）；打牌时是 nil。
    var lounge: Lounge?
    var fovGoal: Float = 48
    var fovRate: Float = 4.5
    weak var view: StageView?
    // 手搓桌（见 HandWash.swift）
    private(set) var handTable = false
    var washing = false
    /// 牌局停着，在等玩家自己拿主意。
    var pausing = false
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
    let iblSource = Entity()
    static let iblExponent: Float = 1.9
    /// 人物用的环境光暗一些，暗部才压得下去，明暗面由主光拉开。
    let peopleSource = Entity()
    static let peopleExponent: Float = 1.45

    func lightPerson(_ e: Entity) {
        guard room?.environment != nil else { return }
        e.components.set(ImageBasedLightReceiverComponent(imageBasedLight: peopleSource))
        for c in e.children { lightPerson(c) }
    }

    func receiveLight(_ e: Entity) {
        guard room?.environment != nil else { return }
        e.components.set(ImageBasedLightReceiverComponent(imageBasedLight: iblSource))
        for c in e.children { receiveLight(c) }
    }

    // 相机
    private(set) var cameraMode: CameraMode = .seat
    var free = FreeCam()
    private(set) var roomTurnValue = 0
    var roomTurn: Int { get { roomTurnValue } set { roomTurnValue = newValue } }
    var waterCups: [Entity] = []
    var drinking: Set<Int> = []
    var patrolT: Float = 0, patrolN = 0, patrolBad = 0, patrolFast: Float = 0, patrolStep: Float = 0, patrolLast: SIMD3<Float>?
    private static let patrolling = ProcessInfo.processInfo.environment["MJ_SPIN"] != nil
    var lastDrink: [Double] = [-99, -99, -99, -99]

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
        fovRate = 4.5
    }

    /// 接到显示层上（见 Stage.swift）。
    func attach(to view: StageView) {
        root.addChild(tilesRoot)
        camera.camera.fieldOfViewInDegrees = 48
        camera.camera.near = 0.02
        camera.camera.far = 30
        root.addChild(camera)
        view.show(root, camera: camera)
        view.lively = { [weak self] in self.map { !$0.pausing || $0.lounge != nil || $0.washing || !$0.animator.isIdle || abs($0.camera.camera.fieldOfViewInDegrees - $0.fitted($0.fovGoal)) > 0.05 || $0.cameraMode == .free } ?? true }
        view.onFrame = { [weak self] dt in
            func spent() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
            let t0 = spent()
            self?.animator.update(dt)
            if let self { self.factory.gather(self.entities) { [weak self] in self?.receiveLight($0) } }
            self?.countFrame(dt, spent() - t0)
        }
        applyCamera(.seat, animated: false)
    }

    // 调试：每 10 秒打印帧率、最慢一帧、人物计算耗时
    var logFrames = false
    private var frames = 0, frameTime = 0.0, worst = 0.0, bodyCost = 0.0, slow = 0
    private var costly = 0.0
    private func countFrame(_ dt: TimeInterval, _ cost: Double) {
        guard logFrames else { return }
        costly = max(costly, cost)
        if cost > 0.008 { debugLog(String(format: "MJ HITCH 这一帧算了 %.0f 毫秒", cost * 1000)) }
        frames += 1; frameTime += dt; worst = max(worst, dt)
        if dt > 1.0 / 45 { slow += 1 }
        if frameTime >= 10 {
            let heat = ["正常", "温热", "偏热", "过热"][min(3, ProcessInfo.processInfo.thermalState.rawValue)]
            debugLog(String(format: "MJ 每帧计算最久 %.1f 毫秒，动作跳变 %d / %d", costly * 1000, RealCharacter.pops, RealCharacter.checked)); costly = 0
            debugLog(String(format: "MJ fps %.1f 画布 %.0fx%.0f worst %.0fms slow %d people %.2fms heat %@ 显卡 %.1fms 合并 %d 张 %d 块", Double(frames) / frameTime, view?.pixels.width ?? 0, view?.pixels.height ?? 0, worst * 1000, slow, bodyCost / Double(frames) * 1000, heat, view?.gpuTime() ?? 0, factory.batches.merged, factory.batches.count))
            frames = 0; frameTime = 0; worst = 0; bodyCost = 0; slow = 0
        }
    }

    /// 搭房间：贴图在后台画，实体在主线程建。
    func buildRoom() async {
        guard room == nil else { return }
        let t0 = CFAbsoluteTimeGetCurrent()
        // 房间和四个人同时载入
        let res = looks
        async let r0 = RealCharacter.load(seat: 0, look: res[0], parent: root)
        async let r1 = RealCharacter.load(seat: 1, look: res[1], parent: root)
        async let r2 = RealCharacter.load(seat: 2, look: res[2], parent: root)
        async let r3 = RealCharacter.load(seat: 3, look: res[3], parent: root)
        let handles = await RoomBuilder.build()
        debugLog(String(format: "MJ 房间 %.2f 秒", CFAbsoluteTimeGetCurrent() - t0))
        room = handles
        if let env = handles.environment {
            iblSource.components.set(ImageBasedLightComponent(source: .single(env), intensityExponent: Self.iblExponent))
            root.addChild(iblSource)
            peopleSource.components.set(ImageBasedLightComponent(source: .single(env), intensityExponent: Self.peopleExponent))
            root.addChild(peopleSource)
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
        for c in characters { lightPerson(c.body) }
        await wearOwnFace(humanSeat)
        buildSideTables()
        var last = animator.time
        animator.every { [weak self] now in
            guard let self else { return false }
            let dt = Float(max(0.0, min(0.1, now - last)))
            last = now
            let t0 = self.logFrames ? CFAbsoluteTimeGetCurrent() : 0
            self.lounge?.before(dt)
            HandContact.tiles = self.lounge == nil && !self.washing ? self.factory.batches.boxes(self.entities) : []
            #if targetEnvironment(simulator)
            if Shoot.gaze { for c in self.characters { c.lookTarget = self.camera.position + [0, 0.05, 0] } }
            #endif
            #if targetEnvironment(simulator)
            if !Shoot.frozen { for c in self.characters { c.update(dt: dt) } }
            #else
            for c in self.characters { c.update(dt: dt) }
            #endif
            if HandContact.mode != nil { HandContact.watch(self.characters) { k in
                let c = self.characters[k / 2], q = Self.seatRotation(k / 2).inverse, h = q.act(c.effectors[k % 2].position), t = q.act(HandContact.held[k]!.position), f = q.act(c.fingertip(k % 2)!)
                return [h, t, f].map { String(format: "(%.2f %.2f %.2f)", $0.x, $0.y, $0.z) } + [(c as? RealCharacter)?.armState(k % 2) ?? ""]
            } }
            self.lounge?.after()
            if self.logFrames { self.bodyCost += CFAbsoluteTimeGetCurrent() - t0 }
            #if targetEnvironment(simulator)
            Shoot.tick(self); if let d = Shoot.cam { self.camera.transform = d.0; self.camera.camera.fieldOfViewInDegrees = d.1; self.refreshFaces(); self.fidget(now); return true }
            #endif
            if self.cameraMode == .free, !self.showcaseOn, Self.debugCamera == nil { if Self.patrolling { self.patrol(dt) }; self.flyFree(dt) }
            let fov = self.camera.camera.fieldOfViewInDegrees, goal = self.fitted(self.fovGoal)
            if abs(fov - goal) > 0.02 { self.camera.camera.fieldOfViewInDegrees = fov + (goal - fov) * min(1, dt * self.fovRate) }
            self.refreshFaces()
            self.fidget(now)
            return true
        }
    }

    /// 换人、捏脸、换表情。人没变就只改脸，不重新载入。
    func recast(_ seat: Int, _ l: Guise) async {
        guard seat < characters.count else { return }
        let old = looks[seat]
        looks[seat] = l
        if old.who == l.who { characters[seat].apply(l); if old.selfie != l.selfie { await wearOwnFace(seat) }; return }
        guard let c = await RealCharacter.load(seat: seat, look: l, parent: root) else { looks[seat] = old; return }
        guard looks[seat].who == l.who else { c.leave(); return }               // 载入时又换了别人
        c.apply(looks[seat])
        let before = characters[seat]
        c.body.isEnabled = before.body.isEnabled
        c.setFirstPerson(seat == humanSeat && lounge == nil && cameraMode.isFirstPerson)
        for side in 0..<2 {
            animator.stop(before.effectors[side])
            c.effectors[side].position = before.effectors[side].position
        }
        lightPerson(c.body)
        characters[seat] = c
        before.leave()
        lounge?.replaced(seat)
        await wearOwnFace(seat)
    }
    private func wearOwnFace(_ seat: Int) async {
        guard seat == humanSeat, seat < characters.count else { return }
        let l = looks[seat], t = l.selfie ? await FaceSwap.texture(for: l.persona) : nil
        if looks[seat].who == l.who { characters[seat].wearFace(t) }
    }
    /// 离开联机桌：别人的样子换回自己选的。
    func restoreCast() async { for s in 0..<4 { let l = Cast.look(s); if looks[s] != l { await recast(s, l) } } }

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
        factory.forget()
        if factory.batches.root.parent == nil { tilesRoot.addChild(factory.batches.root) }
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
            guard let e = entities[t.id], e.position.y > Dim.tableY - 0.05 else { continue }
            let o = e.convert(position: ray.origin, from: nil), d = e.convert(direction: ray.direction, from: nil), b = (min: SIMD3<Float>(-Dim.tileW, -Dim.tileH, -Dim.tileD) / 2, max: SIMD3<Float>(Dim.tileW, Dim.tileH, Dim.tileD) / 2)
            // 稍微放大一点，好点；没点准时看最靠近的那张，牌的下沿多让一截
            let lo = (b.min - 0.0015 - o) / d, hi = (b.max + 0.0015 - o) / d
            let near = simd_reduce_max(simd_min(lo, hi)), far = simd_reduce_min(simd_max(lo, hi))
            if near <= far, far > 0, near < best?.1 ?? .infinity { best = (t.id, near) }
        }
        if let best { return best.0 }
        var loose: (Int, Float)?
        for t in mine {
            guard let e = entities[t.id], e.position.y > Dim.tableY - 0.05 else { continue }
            let o = e.convert(position: ray.origin, from: nil), d = e.convert(direction: ray.direction, from: nil)
            guard abs(d.z) > 1e-4 else { continue }
            let hit = o + d * (-o.z / d.z)                                  // 视线落在牌面那个平面的哪里
            guard abs(hit.x) < Dim.tileW * 0.75, hit.y > -Dim.tileH * 1.15, hit.y < Dim.tileH * 0.85 else { continue }
            if abs(hit.x) < loose?.1 ?? .infinity { loose = (t.id, abs(hit.x)) }
        }
        return loose?.0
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
            if showsKong { show.formUnion(m.melds.filter { $0.isConcealed && $0.tiles.count == 4 }.compactMap { Self.shownTile($0)?.id }) }
            if m.revealed && !m.folded { show.formUnion(m.melds.flatMap { $0.tiles.map(\.id) }) }
        }
        // 连牌面一起比：联机时同一个编号换一局就是另一张牌
        var now: [Int: TileKind] = [:]
        for id in show { if let k = tiles[id]?.kind, !k.isHidden { now[id] = k } }
        for id in Set(now.keys).union(shownFaces.keys) where now[id] != shownFaces[id] {
            if let e = entities[id] { factory.setFace(e, id: id, now[id], all: entities) }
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
    static let laidLean: Float = 1.0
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
        let here = wallOrder.filter { !openIDs.contains($0) }.map { id -> Bool in       // 翻开的金、宝留在原处，不算
            guard let e = entities[id], let w = wallTransforms[id] else { return false }
            return simd_length(e.position - w.translation) < 0.012
        }
        guard let a = here.firstIndex(of: true), let z = here.lastIndex(of: true) else { return [] }
        return (a...z).filter { !here[$0] && $0 > a + 1 && $0 < z - 2 }
    }
    private(set) var wallOrder: [Int] = []
    /// 调试：牌墙里每一张该在还是该没了，跟引擎逐张对。翻开的指示牌留在原处，不算。
    func wallMismatch(_ w: Wall) -> [Int] {
        w.tiles.indices.filter { i in
            let id = w.tiles[i].id
            guard !openIDs.contains(id), let e = entities[id], let t = wallTransforms[id] else { return false }
            return (simd_length(e.position - t.translation) < 0.012) == w.taken[i]
        }
    }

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

    /// 暗杠亮的是哪一张：联机时服务器只给了一张的牌面，就是那张。
    static func shownTile(_ m: Meld) -> Tile? { m.tiles.first { !$0.kind.isHidden } ?? m.tiles.last }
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
            // 杠的第四张摞在上面；暗杠要亮一张时，看得到牌面的那张在上
            let top = isKong && ts.count == 4 ? (meld.isConcealed && showsKong ? Self.shownTile(meld) : ts[3]) : nil
            let row = isKong ? Array(ts.filter { $0.id != top?.id }.prefix(3)) : ts
            let width = Float(row.count) * W
            for (k, t) in row.enumerated() {
                let x = cursor - width + (Float(k) + 0.5) * W
                let rot = meld.isConcealed ? Self.faceDown : Self.faceUp
                out[t.id] = world(seat, [x, D / 2 + 0.0003, meldZ], rot)
            }
            if let top {
                let x = cursor - width / 2
                let rot = meld.isConcealed && !isHuman && !showsKong ? Self.faceDown : Self.faceUp
                out[top.id] = world(seat, [x, D * 1.5 + 0.0006, meldZ], rot)
            }
            cursor -= width + 0.008
        }

        // 手牌
        let handZ: Float = isHuman ? 0.405 : 0.392
        // 自己的手牌：大小和位置按设置来，左不碰上家的碰杠，右不碰自己的碰杠
        let mine = isHuman && !m.revealed
        let edge: (l: Float, r: Float) = (-0.346, m.melds.isEmpty ? 0.366 : cursor)
        var size: Float = 1
        if mine { size = max(0.8, min(Pref.tileSize, (edge.r - edge.l) / ((Float(m.hand.count) + 1.45) * W))) }
        let laid = mine && cameraMode == .overhead          // 俯视时手牌往后躺，从上面也看得清是什么
        let w = W * size
        let rot: simd_quatf = m.revealed ? (m.folded ? Self.faceDown : Self.faceUp) : (laid ? simd_quatf(angle: -Self.laidLean, axis: [1, 0, 0]) : isHuman ? Self.humanLean : Self.upright)
        let y: Float = m.revealed ? D / 2 + 0.0003 : laid ? size * (H * cos(Self.laidLean) + D * sin(Self.laidLean)) / 2 + 0.0004 : H * size / 2 + 0.0004
        var left: Float = -0.31
        if isHuman {
            let row = Float(m.hand.count) * w, after = mine ? 1.45 * w : m.winTiles.isEmpty ? 0 : W * 0.5 + Float(m.winTiles.count) * H        // 右边给刚摸的牌、胡的牌留位子
            switch Pref.tileSpot {
            case ..<0: left = edge.l
            case 0: left = -row / 2
            default: left = edge.r - row - after
            }
            left = max(edge.l, min(left, edge.r - row - after))
        }
        var x: Float = left + w / 2
        func place(_ p: SIMD3<Float>, _ r: simd_quatf) -> Transform { var t = world(seat, p, r); t.scale = SIMD3(repeating: size); return t }
        for t in m.hand {
            var yy = y
            var zz = handZ
            if isHuman && !m.revealed && (t.id == selected || raised.contains(t.id)) {
                yy += (laid ? 0.004 : 0.014) * size
                zz -= laid ? 0.012 * size : 0.004
            }
            out[t.id] = place([x, yy, m.revealed ? 0.39 : zz], rot)
            x += w
        }
        if let d = m.drawn {
            x += w * 0.45
            var yy = y
            var zz = handZ
            if isHuman && !m.revealed && (d.id == selected || raised.contains(d.id)) { yy += (laid ? 0.004 : 0.014) * size; zz -= laid ? 0.012 * size : 0.004 }
            if drawnOnTop.contains(d.id), !m.revealed {          // 有人习惯把刚摸的牌横搁在手牌上面
                out[d.id] = place([x - w * 3.2, (H + D / 2) * size + 0.001, zz], simd_quatf(angle: .pi / 2, axis: [0, 1, 0]) * Self.faceDown)
            } else {
                out[d.id] = place([x, yy, m.revealed ? 0.39 : zz], rot)
            }
            x += w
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
                let p = Self.riverSpot(min(k, 23))
                var tr = world(seat, [p.x, D * Self.riverScale / 2 + 0.0003, p.y], Self.faceUp)
                tr.scale = SIMD3(repeating: Self.riverScale)
                out[t.id] = tr
            }
        }

        // 花牌：排在自己手牌前面，一排放不下就叠上去（放在左手边会压到邻家的碰杠）
        for (k, t) in m.flowers.enumerated() {
            let px = -0.295 + Float(k % 9) * W * 0.99
            let py = D / 2 + Float(k / 9) * D + 0.0003
            out[t.id] = world(seat, [px, py, isHuman ? 0.343 : 0.346], Self.faceUp)
        }
        return out
    }

    /// 一排手牌从哪到哪（座位局部坐标的 x），手去拢牌、推牌时用。
    func rackSpan(_ seat: Int) -> (x0: Float, x1: Float) {
        let q = Self.seatRotation(seat).inverse, tg = targets(for: seat)
        let xs = seats[seat].hand.compactMap { t in tg[t.id].map { (q.act($0.translation).x, $0.scale.x * Dim.tileW / 2) } }
        guard let a = xs.map({ $0.0 - $0.1 }).min(), let b = xs.map({ $0.0 + $0.1 }).max() else { return (-0.31, 0.08) }
        return (a, b)
    }
    /// 设置里改了手牌大小、位置：马上挪过去。
    func applyRack() {
        guard lounge == nil, !washing, !seats[humanSeat].hand.isEmpty else { return }
        settle(humanSeat)
        layout(humanSeat, duration: 0.2)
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
        simd_length(a.translation - b.translation) + abs(1 - abs(simd_dot(a.rotation.vector, b.rotation.vector))) + abs(a.scale.x - b.scale.x) * 0.1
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
        for s in 0..<4 { settle(s) }
        if !onTable.isEmpty {
            // 靠里的先进洞，外圈的等手推过来再走，散着往下掉
            sweepIn(1.15)
            await animator.wait(0.30)
            SoundEngine.shared.play(.pushTiles)
            for e in onTable {
                let p = e.position, far = simd_length(SIMD2(p.x, p.z)), late = Double(far) * 1.25 + .random(in: 0...0.16)
                var mid = e.transform
                mid.translation = [p.x * 0.30 + .random(in: -0.02...0.02), Dim.tableY + Dim.tileD / 2 + .random(in: 0...0.012), p.z * 0.30 + .random(in: -0.02...0.02)]
                mid.rotation = simd_quatf(angle: .random(in: -1.6...1.6), axis: [0, 1, 0]) * e.orientation
                animator.launch(e, to: mid, duration: 0.40 + Double(far) * 0.5, ease: .easeInOut, delay: late) { [weak self, weak e] in
                    guard let self, let e else { return }
                    var down = e.transform
                    down.translation = [down.translation.x * 0.45, Dim.tableY - 0.07, down.translation.z * 0.45]
                    down.rotation = simd_quatf(angle: .random(in: -0.8...0.8), axis: simd_normalize([.random(in: -1...1), 0.2, .random(in: -1...1)])) * e.orientation
                    self.animator.launch(e, to: down, duration: 0.20, ease: .hit)
                }
            }
            await animator.wait(1.45)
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
        await breather(onTable.isEmpty ? 3.0 : 3.6)
        watch([0, Dim.tableY, 0], except: nil)
        // 四道墙依次升起
        for (i, t) in wallTiles.enumerated() {
            guard let e = entities[t.id], let tr = wallTransforms[t.id] else { continue }
            let delay = Double(i / 2 % 18) * 0.010 + Double(i % 2) * 0.03
            animator.launch(e, to: tr, duration: 0.85, ease: .easeInOut, delay: delay)
        }
        await animator.wait(1.15)
    }

    func setWinds(dealer: Int) {
        guard let room else { return }
        for s in 0..<4 { if let m = Self.windSigns[(s - dealer + 4) % 4] { room.windLabels[s].model?.materials = [m] } }
    }
    /// 四块风牌只画一次。
    private static let windSigns: [UnlitMaterial?] = ["东", "南", "西", "北"].enumerated().map { w, n in
        let img = ProceduralTextures.label(n, size: CGSize(width: 96, height: 96), fontSize: 70,
                                           color: w == 0 ? UIColor(red: 1, green: 0.35, blue: 0.25, alpha: 1) : UIColor(white: 0.9, alpha: 1),
                                           background: UIColor(white: 0.06, alpha: 1))
        guard let tex = ProceduralTextures.texture(img) else { return nil }
        var m = UnlitMaterial()
        m.color = .init(tint: .white, texture: .init(tex))
        return m
    }

    func setTurn(_ seat: Int?) {
        turnNow = seat
        guard let room else { return }
        for (s, l) in room.turnLights.enumerated() {
            let on = s == seat
            l.model?.materials = [on ? Self.lampOn : Self.lampOff]
        }
    }
    private static let lampOn = UnlitMaterial(color: UIColor(red: 1.0, green: 0.62, blue: 0.15, alpha: 1)), lampOff = UnlitMaterial(color: UIColor(red: 0.22, green: 0.10, blue: 0.03, alpha: 1))

    /// 掷骰：镜头推近骰仓，庄家伸手按骰子键，骰子在罩子里翻滚停下，镜头再收回。
    func rollDice(_ values: [Int], dealer: Int = 0, byHand flick: SIMD2<Float>? = nil) async {
        if handTable { await throwDice(values, dealer: dealer, flick: flick); return }
        let saved = cameraMode
        let top = Dim.tableY
        if saved != .free { animator.launch(camera, to: Self.look(from: [0.05, top + 0.16, 0.24], at: [0, top + 0.01, -0.01]),
                        duration: 0.9, ease: .easeInOut) }
        watch([0, top, 0], except: nil)
        if characters.count == 4 {
            let c = characters[dealer]
            settle(dealer)
            let button = c.world([0.0, top + 0.022, 0.07])
            c.lookTarget = button
            c.setAim(button, side: 1)
            c.setGrip(1, 0.24)
            c.setRoll(1, 0.15)
            await animator.move(c.effectors[1], to: Transform(translation: button + [0, 0.034, 0]), duration: 0.62, arc: 0.045, ease: .reach)
            await animator.move(c.effectors[1], to: Transform(translation: button), duration: 0.10, ease: .hit)
            SoundEngine.shared.play(.button, seat: dealer)
            animator.launch(c.effectors[1], to: Transform(translation: button + [0, 0.030, 0]), duration: 0.16, ease: .easeOut)
            Task { [weak self] in await self?.animator.wait(0.22); self?.relax(dealer) }
            c.lookTarget = [0, top, 0]
        } else {
            await animator.wait(0.6)
        }
        SoundEngine.shared.play(.dice)
        // 底盘连着震几下，骰子在罩子里真的蹦、撞、滚，最后自己停稳
        let roll = DiceRoll(from: dice.map { .init(p: $0.position, q: $0.orientation) }, velocity: [.zero, .zero], spin: [.zero, .zero], floor: 0, wall: .round(0.040),
                            kicks: [(0.02, 1.0), (0.22, 0.95), (0.42, 0.9), (0.62, 0.8), (0.80, 0.55)], show: values)
        await play(roll, speed: 0.80, quiet: true)
        react(to: values, dealer: dealer)
        await animator.wait(0.9)       // 让人看清点数
        for c in characters { c.lookTarget = nil }
        if cameraMode != .free { await animator.move(camera, to: cameraTransform(cameraMode), duration: 0.9, ease: .easeInOut) }
    }

    /// 照着算好的骰子轨迹放一遍。
    func play(_ r: DiceRoll, speed: Float, quiet: Bool = false) async {
        let t0 = animator.time
        var next = 0
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var done = false
            animator.every { [weak self] now in
                guard let self, !done else { return false }
                let t = Float(now - t0) * speed
                for (i, d) in self.dice.enumerated() { let p = r.at(t, i); d.position = p.p; d.orientation = p.q }
                while next < r.hits.count, r.hits[next].t <= t {
                    if !quiet { SoundEngine.shared.play(.clack, seat: next % 2, volume: 0.12 + 0.62 * r.hits[next].loud) }
                    next += 1
                }
                if t >= r.seconds { done = true; cont.resume(); return false }
                return true
            }
        }
    }
    /// 大家都看过来。眼睛先到，各人反应快慢不一样。
    func watch(_ p: SIMD3<Float>, except seat: Int?) {
        for (s, c) in characters.enumerated() where s != seat {
            Task { [weak self] in
                await self?.animator.wait(Double.random(in: 0.05...0.5))
                c.lookTarget = p
                c.setPosture(Float.random(in: 0.03...0.11), seconds: Float.random(in: 1.6...2.6))
            }
        }
    }
    /// 骰子停了：有人点头数数，有人往后靠，点数大的有人乐。
    func react(to values: [Int], dealer: Int) {
        for (s, c) in characters.enumerated() where s != humanSeat {
            let k = Int.random(in: 0...3)
            Task { [weak self] in
                guard let a = self?.animator else { return }
                await a.wait(Double.random(in: 0.05...0.45))
                if k == 0 || s == dealer { for _ in 0..<2 { c.setNod(-0.10); await a.wait(0.17); c.setNod(0); await a.wait(0.16) } }
                if k == 1 { c.setMood(0.6, seconds: 1.4) }
                if k == 2 { c.setPosture(-0.08, seconds: 1.5) }
            }
        }
    }

    // MARK: - 等洗牌

    /// 四个人把桌上的牌往中间的洞里推：两只手从两边拢过来，推到一半换个地方再来一把。
    private func sweepIn(_ seconds: Double) {
        let top = Dim.tableY
        for s in 0..<characters.count {
            let c = characters[s], late = Double.random(in: 0...0.18)
            for side in 0..<2 {
                let x: Float = side == 0 ? -1 : 1
                c.setGrip(side, 0.10); c.setRoll(side, 0.55)
                Task { [weak self] in
                    guard let self else { return }
                    func go(_ px: Float, _ z: Float, _ t: Double, _ arc: Float, _ e: Animator.Ease) async {
                        await self.animator.move(c.effectors[side], to: Transform(translation: self.world(s, [x * px, 0.034, z], Self.upright).translation), duration: t, arc: arc, ease: e)
                    }
                    await self.animator.wait(late + (side == 0 ? 0 : 0.05))
                    let wide = Float.random(in: 0.24...0.31)
                    await go(wide, 0.37, 0.30, 0.03, .reach)
                    await go(0.075, 0.19, seconds * 0.42, 0, .easeInOut)
                    await go(wide * 0.62, 0.34, 0.24, 0.035, .reach)
                    await go(0.06, 0.16, seconds * 0.34, 0, .easeInOut)
                    self.relax(s, side: side)
                }
            }
            c.lookTarget = [0, top, 0]
        }
    }

    /// 机器哗啦哗啦洗着，人就歇着：两个人搭话，另外的伸懒腰、活动脖子、四处看。
    private func breather(_ seconds: Double) async {
        let others = (0..<characters.count).filter { $0 != humanSeat || !cameraMode.isFirstPerson }.shuffled()
        guard others.count >= 2 else { await animator.wait(seconds); return }
        let a = others[0], b = others[1], A = characters[a], B = characters[b], up = SIMD3<Float>(0, 0.05, 0)
        for (k, s) in others.dropFirst(2).enumerated() {
            let c = characters[s]
            Task { [weak self] in
                await self?.animator.wait(0.25 + Double(k) * 0.4 + .random(in: 0...0.4))
                c.lookTarget = nil
                c.setPosture(.random(in: -0.12 ... -0.04), seconds: Float(seconds) * 0.7)
                if let self, Float.random(in: 0...1) < 0.4, self.animator.time - self.lastDrink[s] > 60 { await self.drinkWater(s) } else { c.performer?.bit() }
            }
        }
        await animator.wait(0.25)
        B.lookTarget = A.mouthPoint + up
        await animator.wait(0.18)
        A.lookTarget = B.mouthPoint + up
        let say = Float(seconds) * 0.48
        A.performer?.overlay(["gestic_talk_neutral_01", "gestic_talk_relaxed_01", "gestic_talk_neutral_02"].randomElement()!, from: .random(in: 1...15), seconds: say, fadeIn: 0.4, fadeOut: 0.6, weight: 0.85)
        A.talk(say); A.setMood(0.4, seconds: say)
        B.performer?.overlay("gestic_listen_accept_0\([1, 3].randomElement()!)", seconds: say, fadeIn: 0.5, fadeOut: 0.6, weight: 0.6)
        await animator.wait(Double(say))
        if Bool.random() {                                                      // 说完一起乐，或者对方回一句
            for c in [A, B] { c.setMood(1, seconds: 1.4); c.performer?.overlay("gestic_laugh_low", from: .random(in: 0.3...1), seconds: 1.2, fadeIn: 0.3, fadeOut: 0.6, weight: 0.7) }
        } else {
            B.talk(1.0); B.setMood(0.5, seconds: 1.2)
            B.performer?.overlay("gestic_talk_relaxed_01", from: .random(in: 1...15), seconds: 1.0, fadeIn: 0.3, fadeOut: 0.5, weight: 0.8)
        }
        await animator.wait(max(0.1, seconds - Double(say) - 0.43))
    }

    // MARK: - 出牌落点（动作在 Choreography.swift）

    /// 河牌比手里的牌大一圈，坐着不换角度也看得清。四家的河像风车一样错开，各占一条，正好填满中控台到牌墙之间的空地。
    static let riverScale: Float = 1.4
    /// 第 k 张河牌的大致位置（座位局部坐标）：前两排各六张，第三排八张，再多就补在前两排右边。
    static func riverSpot(_ k: Int) -> SIMD2<Float> {
        let (row, col) = k < 12 ? (k / 6, k % 6) : k < 20 ? (2, k - 12) : ((k - 20) / 2 % 2, 6 + k % 2)
        return [-0.0815 + Float(col) * 0.0452, 0.131 + Float(row) * 0.0577]
    }
    /// 真人出牌：在河里大致的位置随手一丢，会歪、会偏，但不会压在别的牌上。
    func placeDiscard(seat: Int, index k: Int, across: Bool = false) -> Transform {
        let R = Self.riverScale, W = Dim.tileW * R, H = Dim.tileH * R, D = Dim.tileD * R, gap: Float = 0.0015
        if k >= 24, seats[seat].discards.count > k - 24, var under = discardPlacement[seats[seat].discards[k - 24].id] {      // 极少见：河里满了，摞在第一排上面
            under.translation.y += D + 0.0003
            return under
        }
        let spot = Self.riverSpot(k)
        var x = spot.x + Float.random(in: -0.0015...0.0015), z = spot.y + Float.random(in: -0.002...0.002)
        let yaw = Float.random(in: -0.05...0.05) + (across ? .pi / 2 : 0)
        // 推开重叠：和桌上已有的河牌保持距离
        let q = Self.seatRotation(seat)
        // 对方的牌相对这张是横着还是竖着，决定两张牌各方向至少要隔多远
        let others = discardPlacement.values.map { t -> (p: SIMD3<Float>, gap: SIMD2<Float>) in
            let lying = abs((q.inverse * t.rotation).act([1, 0, 0]).x) < 0.7
            let a = across ? SIMD2(H, W) : SIMD2(W, H), b = lying ? SIMD2(H, W) : SIMD2(W, H)
            return (q.inverse.act(t.translation - [0, Dim.tableY, 0]), (a + b) / 2 + gap)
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
            z = max(0.130, min(0.250, z))                    // 里面是中控台，外面是牌墙
            if !moved { break }
        }
        var t = world(seat, [x, D / 2 + 0.0003, z], simd_quatf(angle: yaw, axis: [0, 1, 0]) * Self.faceUp)
        t.scale = SIMD3(repeating: R)
        return t
    }

    /// 一局结束：胡的人和要验牌的人摊开，其余的人把牌扣着推倒，不给看。
    func revealAll(hands: [[Tile]], show: Set<Int>) {
        for s in 0..<4 where !seats[s].revealed {
            seats[s].folded = !show.contains(s) && s != humanSeat
            settle(s)
            let won = Set(seats[s].winTiles.map(\.id))             // 胡的那张已经摆在旁边了
            seats[s].hand = hands[s].filter { !won.contains($0.id) }.sortedForHand(wildcard: wildKind)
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

    static func fov(_ m: CameraMode) -> Float { m == .overhead ? 44 : m == .lookUp ? 62 : 48 }
    /// 别人的牌不管从哪个角度看，牌面都是一片空白：没亮出来的牌根本不贴牌面（见 refreshFaces），所以镜头可以随便转。
    func cameraTransform(_ mode: CameraMode) -> Transform {
        if let d = Self.debugCamera { fovGoal = d.1; return d.0 }
        let top = Dim.tableY
        // 屏幕偏方或竖着时上下看得更多：镜头抬起来一点，多出来的给上面，别看到自己的身子
        let base = Self.fov(mode)
        let more = (fitted(base) - base) * .pi / 180 / 2 * 0.80
        func tall(_ t: Transform) -> Transform { var x = t; x.rotation = t.rotation * simd_quatf(angle: more, axis: [1, 0, 0]); return x }
        switch mode {
        case .seat:
            return tall(Self.look(from: [0, top + 0.37, 0.67], at: [0, top - 0.01, 0.10]))
        case .lookUp:
            return tall(Self.look(from: [0, top + 0.60, 0.67], at: [0, top - 0.040, -0.055]))          // 手牌离屏幕底边远一点，别跟系统的白条挤在一起
        case .overhead:
            return Self.look(from: [0, top + 1.16, 0.26], at: [0, top, 0.01])
        case .cinematic:
            return Self.look(from: [0.33, top + 0.62, 0.66], at: [-0.10, top, -0.04])
        case .free:
            return camera.transform          // 由 flyFree 每帧推着走
        }
    }

    /// 牌友胸前在屏幕上的位置（0...1），名牌贴在那里，不挡脸。第一人称时返回 nil。
    func badgeAnchor(_ seat: Int, aspect: Float) -> SIMD2<Float>? {
        guard !cameraMode.isFirstPerson || Self.debugCamera != nil else { return nil }
        return project(Self.seatRotation(seat).act([0, cameraMode == .free ? 1.52 : 0.90, cameraMode == .free ? 0.80 : 0.70]), aspect: aspect)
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
            animator.stop(camera)
            startFree()
        }
        if mode != .free, cameraMode == .free { clearFade() }
        let relay = (cameraMode == .overhead) != (mode == .overhead)
        cameraMode = mode
        if relay, animated { applyRack() }
        if mode == .free {                         // 转着看的时候，自己也是桌上的一个人
            if humanSeat < characters.count { characters[humanSeat].setFirstPerson(false) }
            return
        }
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
        fovGoal = Self.fov(mode)
        fovRate = 11
        let tr = cameraTransform(mode)
        if animated {
            animator.launch(camera, to: tr, duration: 0.35 * animator.speed, ease: .easeOut)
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
        dragFree(dx, dy)
    }

    func zoom(_ factor: Float) {
        guard cameraMode == .free else { return }
        zoomFree(factor)
    }
}
