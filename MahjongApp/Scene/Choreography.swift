import RealityKit
import Foundation
import UIKit
import MahjongCore

/// 打牌的手上功夫：每个动作都拆成真人的步骤，速度按距离算、每次略有不同，
/// 十种出牌手法、七种摸牌手法、一张张理牌、打完再插牌、等牌时有小动作。
/// 花样用“抽牌堆”轮换：抽完才重洗，也不会连着两次一样；各人的习惯只影响每种放几张。
enum DiscardStyle: Int, CaseIterable { case slap, flick, place, toss, push, topple, flip, knock, hesitate, spin }
enum DrawStyle: Int, CaseIterable { case examine, straight, feel, peek, tap, onTop, slam }

extension TableScene {

    // MARK: 花样轮换

    /// weights：每种花样在一轮里出现几次。
    private func pick(_ key: String, _ weights: [Int]) -> Int {
        var bag = decks[key] ?? []
        if bag.isEmpty {
            bag = weights.enumerated().flatMap { Array(repeating: $0.offset, count: $0.element) }.shuffled()
        }
        if bag.count > 1, bag.last == lastPick[key], let i = bag.indices.dropLast().last(where: { bag[$0] != lastPick[key] }) { bag.swapAt(i, bag.count - 1) }
        let r = bag.removeLast()
        decks[key] = bag
        lastPick[key] = r
        return r
    }
    /// 从一堆花样里抽一个，抽完再洗，不会老重复。
    func draw(_ key: String, _ kinds: [Int]) -> Int {
        var w = Array(repeating: 0, count: (kinds.max() ?? 0) + 1)
        for k in kinds { w[k] += 1 }
        return pick(key, w)
    }
    private func discardStyle(_ seat: Int) -> DiscardStyle {
        // 拍 甩 放 抛 推 立着倒 扣着翻 磕两下 犹豫 旋
        let w: [[Int]] = [[1, 2, 2, 2, 1, 1, 1, 1, 0, 1], [0, 1, 3, 1, 2, 1, 1, 1, 2, 0], [1, 2, 1, 1, 2, 2, 2, 0, 1, 1], [4, 2, 0, 3, 0, 1, 1, 1, 0, 2]]
        return DiscardStyle(rawValue: Self.forced("MJ_DISCARD") ?? pick("d\(seat)", w[seat % 4]))!
    }
    private func drawStyle(_ seat: Int) -> DrawStyle {
        // 端详 直接放 盲摸 掀角偷看 磕一下 搁上面 拍下
        let w: [[Int]] = [[2, 3, 2, 0, 1, 0, 0], [3, 1, 1, 2, 1, 1, 0], [1, 2, 2, 1, 1, 2, 0], [0, 3, 2, 0, 2, 1, 2]]
        return DrawStyle(rawValue: Self.forced("MJ_DRAW") ?? pick("m\(seat)", w[seat % 4]))!
    }
    private static func forced(_ k: String) -> Int? {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment[k].flatMap(Int.init)      // 调试：固定某一种
        #else
        return nil
        #endif
    }

    // MARK: 基本功

    /// 第一人称时动作要利落，手也不能老挡着牌。
    func isFirstPerson(_ seat: Int) -> Bool { seat == humanSeat }
    private func person(_ seat: Int) -> (any TablePerson)? { seat < characters.count ? characters[seat] : nil }
    private func chance(_ p: Float) -> Bool { Float.random(in: 0...1) < p }
    private func pos(_ id: Int) -> SIMD3<Float>? { entities[id]?.position }

    /// 手移动要多久：越远越久（人手的规律），再加上各人快慢和一点随机。
    func pace(_ seat: Int, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> TimeInterval {
        let t = (0.15 + 0.50 * Double(simd_length(a - b))) * (person(seat)?.habit.tempo ?? 1) * Double.random(in: 0.88...1.16)
        return max(0.11, min(0.74, isFirstPerson(seat) ? t * 0.72 : t))
    }

    /// 手掌按在一张牌上时的位置（掌心比牌面高一点）。
    func grip(_ p: SIMD3<Float>) -> Transform { Transform(translation: p + [0, 0.028, 0]) }

    /// 自己的手牌放大以后，捏的地方也要高一点，手指才不会扎进牌里。
    private func gripHigh(_ seat: Int, _ p: SIMD3<Float>, _ scale: Float) -> Transform { grip(p + [0, (scale - 1) * (isFirstPerson(seat) ? Dim.tileH * 0.42 : Dim.tileD * 0.5), 0]) }
    private func ownScale(_ seat: Int, at p: SIMD3<Float>) -> Float {
        guard isFirstPerson(seat), Self.seatRotation(seat).inverse.act(p).z > 0.385 else { return 1 }
        return (seats[seat].hand + (seats[seat].drawn.map { [$0] } ?? [])).compactMap { entities[$0.id] }.first { simd_distance($0.position, p) < 0.02 }?.scale.x ?? 1
    }

    /// 手不走直线：往外侧绕一点。
    private func bow(_ seat: Int, _ side: Int, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        Self.seatRotation(seat).act([(side == 0 ? -1 : 1) * Float.random(in: 0.04...0.11) * simd_length(a - b), 0, 0])
    }

    /// 伸手：边伸边张开手指，到了才捏。
    func reach(_ seat: Int, side: Int = 1, to p: SIMD3<Float>, arc: Float = 0.03, hurry: Double = 1) async {
        var waited = 0.0                                   // 正喝着水呢，先把杯子放下
        while side == 1, drinking.contains(seat), waited < 5, !Task.isCancelled { await animator.wait(0.1); waited += 0.1 }
        guard let c = person(seat) else { return }
        let h = c.effectors[side], g = gripHigh(seat, p, ownScale(seat, at: p)), from = h.position, far = Double(max(0, 0.10 - Self.seatRotation(seat).inverse.act(p).z))      // 够对面要欠身，多给一点时间
        let t = pace(seat, from, g.translation) * hurry + far * 0.5
        c.lookTarget = p                                   // 眼睛先到，手后到
        c.setAim(p, side: side)
        c.setRaise(side, 0)
        c.setGrip(side, 0.35)
        await animator.move(h, to: g, duration: t, arc: arc + 0.05 * simd_length(from - g.translation), bow: bow(seat, side, from, p), ease: .reach)
        c.setGrip(side, 1)
        if !isFirstPerson(seat) { await animator.wait(Double.random(in: 0.03...0.08)) }
        waited = 0                                    // 手真碰到牌了才拿起来走
        while waited < 0.27, c.reachGap(side) > 0.035, !Task.isCancelled { await animator.wait(0.03); waited += 0.03 }
        #if targetEnvironment(simulator)
        debugLog(String(format: "MJ GRAB %.2f 座位%d 手%d 差 %.0f 目标 %.2f %.2f %.2f 弯 %.2f", animator.time, seat, side, c.reachGap(side) * 1000, Self.seatRotation(seat).inverse.act(p).x, p.y, Self.seatRotation(seat).inverse.act(p).z, (c as? RealCharacter)?.stooping ?? 0))
        if c.reachGap(side) > 0.07 { let l = Self.seatRotation(seat).inverse.act(p); debugLog(String(format: "MJ REACH 座位%d 手%d 差 %.0f 毫米 目标 %.2f %.2f %.2f", seat, side, c.reachGap(side) * 1000, l.x, l.y, l.z)) }
        #endif
    }

    /// 手和牌一起移动（手拿着牌）。
    func carry(_ seat: Int, side: Int = 1, tile e: Entity, to tr: Transform, duration: TimeInterval? = nil,
               arc: Float, look: Bool = true, ease: Animator.Ease = .reach) async {
        let t = duration ?? pace(seat, e.position, tr.translation)
        let b = bow(seat, side, e.position, tr.translation) * 0.5
        if let c = person(seat) {
            if look { c.lookTarget = tr.translation }
            c.setAim(tr.translation, side: side)
            animator.launch(c.effectors[side], to: gripHigh(seat, tr.translation, tr.scale.x), duration: t, arc: arc, bow: b, ease: ease)
        }
        #if targetEnvironment(simulator)
        if HandContact.mode != nil { HandContact.held[seat * 2 + side] = e }
        defer { if HandContact.held[seat * 2 + side] === e { HandContact.held[seat * 2 + side] = nil } }
        #endif
        await animator.move(e, to: tr, duration: t, arc: arc, bow: b, ease: ease)
    }

    /// 几张牌一起拿（起牌、碰、杠）。
    func carry(_ seat: Int, side: Int = 1, tiles: [(Entity, Transform)], arc: Float, duration: TimeInterval? = nil) async {
        guard !tiles.isEmpty else { return }
        let n = Float(tiles.count)
        let a = tiles.reduce(SIMD3<Float>()) { $0 + $1.0.position } / n, b = tiles.reduce(SIMD3<Float>()) { $0 + $1.1.translation } / n
        let t = duration ?? pace(seat, a, b), w = bow(seat, side, a, b) * 0.5
        if let c = person(seat) {
            c.lookTarget = b
            c.setAim(b, side: side)
            animator.launch(c.effectors[side], to: grip(b), duration: t, arc: arc, bow: w, ease: .reach)
        }
        for (e, tr) in tiles { animator.launch(e, to: tr, duration: t, arc: arc, bow: w, ease: .reach) }
        await animator.wait(t)
    }

    /// 松手，手收回桌边（每次搁的地方不完全一样）。
    func relax(_ seat: Int, side: Int = 1, delay: TimeInterval = 0) {
        guard let c = person(seat) else { return }
        lastAction[seat] = animator.time
        c.lookTarget = nil
        c.setAim(nil, side: side)
        c.setGrip(side, 0)
        c.setRoll(side, isFirstPerson(seat) ? 0 : Float.random(in: 0.05...0.45))
        c.setRaise(side, 0)
        let h = c.effectors[side], to = c.restPoint(side)
        // 收手要从自己面前的牌墙上面越过去，不能穿过去
        let over: Float = Self.seatRotation(seat).inverse.act(h.position).z < 0.27 ? 0.085 : 0.012
        animator.launch(h, to: Transform(translation: to), duration: pace(seat, h.position, to) * 1.35, arc: over,
                        bow: bow(seat, side, h.position, to), ease: .reach, delay: delay)
        c.letGo(side)
    }

    func talk(_ seat: Int, seconds: Float) { person(seat)?.talk(seconds) }

    /// 胡了的人笑着往后一靠；点炮的懊恼，其余人凑过去看牌、撇嘴。
    func smile(_ winner: Int, from loser: Int?) {
        for (s, c) in characters.enumerated() {
            if s == winner { react(s, ["laugh", "smile", "smirk"], after: 0.2, seconds: .random(in: 3...4.5)) }
            else if s == loser { react(s, ["shock", "grit", "pity", "cry"], after: 0.25, seconds: .random(in: 2.4...3.4)) }
            else { react(s, ["blank", "scorn", "doubt", "hmm"], after: .random(in: 0.4...1.1), seconds: .random(in: 1.8...2.8)) }
            c.setPosture(s == winner ? 0.04 : Float.random(in: 0.04...0.12), seconds: 3)
        }
    }
    /// 脸上有反应：过一小会儿才上脸，每次随机挑一个。自己看不见自己，不做。
    func react(_ s: Int, _ faces: [String], after: Double = 0.3, seconds: Float = 1.8, chance p: Float = 1) {
        guard s < characters.count, !isFirstPerson(s), chance(p), let e = faces.compactMap(Emote.find).randomElement() else { return }
        let c = characters[s]
        Task { [weak self] in
            await self?.animator.wait(after)
            guard let self, self.characters.indices.contains(s), self.characters[s] === c else { return }
            c.play(e, seconds: seconds)
        }
    }

    /// 让别人留意某个地方。
    private func attract(_ p: SIMD3<Float>?, except seat: Int) {
        for (s, c) in characters.enumerated() where s != seat { c.setInterest(p) }
    }

    /// 正式动作开始前，收掉正在做的小动作，动过的牌放回原位。
    func settle(_ seat: Int) {
        lastAction[seat] = animator.time
        if gestures[seat] != nil { relax(seat, side: 0) }          // 理牌理到一半被打断：左手也要收回来，不然一直悬在牌上
        gestures[seat]?.cancel()
        gestures[seat] = nil
        let moved = fiddled[seat]
        fiddled[seat] = []
        if !moved.isEmpty {
            let tg = targets(for: seat)
            for id in moved { if let e = entities[id], let tr = tg[id] { animator.launch(e, to: tr, duration: 0.16) } }
        }
        guard let c = person(seat) else { return }
        for s in 0..<2 where c.effectors.count > s { c.setRaise(s, 0); c.setRoll(s, 0) }
    }

    private func gesture(_ seat: Int, _ body: @escaping @MainActor () async -> Void) {
        gestures[seat]?.cancel()
        gestures[seat] = Task { [weak self] in
            await body()
            guard !Task.isCancelled, let self else { return }
            self.gestures[seat] = nil
        }
    }

    /// 牌在桌子那头：坐那边的人顺手拿起来递到桌子中间，不用趴过去够。返回帮忙的人，接过牌以后让他收手。
    private func handOver(_ seat: Int, _ group: [Entity]) async -> Int? {
        guard !group.isEmpty, !washing, person(seat) != nil else { return nil }
        let q = Self.seatRotation(seat), at = group.reduce(SIMD3<Float>()) { $0 + $1.position } / Float(group.count), l = q.inverse.act(at)
        guard l.z < -0.07 || abs(l.x) > 0.25 && l.z < 0.13 else { return nil }          // 远处，或者斜对面的墙角
        let near = (1..<4).map { (seat + $0) % 4 }.min { simd_distance(at, Self.seatRotation($0).act([0, at.y, 0.4])) < simd_distance(at, Self.seatRotation($1).act([0, at.y, 0.4])) }!
        guard !drinking.contains(near), let helper = person(near) else { return nil }
        settle(near)
        // 旁边的人递到这家手边；对面的人不用探身，把牌贴着桌面推滑过来
        let across = (near - seat + 4) % 4 == 2, flat = Dim.tileD * (group.count > 2 ? 1 : 0.5) + 0.0004
        let top = Dim.tableY + (across ? flat : flat + 0.045), x: Float = (near - seat + 4) % 4 == 3 ? -0.06 : 0.17
        let to = q.act([x, 0, seat == humanSeat ? 0.20 : 0.135]) + [0, top, 0], hand = across ? q.act([x, 0, -0.06]) + [0, top, 0] : to
        await reach(near, to: at, hurry: 0.55)
        guard !Task.isCancelled else { return near }
        SoundEngine.shared.play(.tileSlide, seat: near, volume: 0.5)
        helper.setRoll(1, 0.4)
        let t = max(0.22, pace(near, at, hand) * 0.85), c = person(seat)!
        func shifted(_ d: SIMD3<Float>) -> [(Entity, Transform)] { group.map { e in var x = e.transform; x.translation += d; return (e, x) } }
        c.lookTarget = to
        if across { await carry(near, tiles: shifted(hand - at), arc: 0.02, duration: t) }
        c.setAim(to, side: 1); c.setGrip(1, 0.35)                              // 这边同时伸手去接
        animator.launch(c.effectors[1], to: Transform(translation: to + q.act([0.02, 0.045, 0.06])), duration: 0.30, arc: 0.03, ease: .reach)
        if across {
            SoundEngine.shared.play(.tileSlide, seat: near, volume: 0.6)
            for (e, tr) in shifted(to - hand) { animator.launch(e, to: tr, duration: 0.30, ease: .easeOut) }
            relax(near)
            await animator.wait(0.27)
        } else { await carry(near, tiles: shifted(hand - at), arc: 0.02, duration: t) }
        return near
    }

    // MARK: 起牌、理牌

    /// 起牌：轮到谁，谁伸手去牌墙拿两墩（4 张）。
    func animateDeal(seat: Int, tiles dealt: [Tile]) async {
        settle(seat)
        seats[seat].hand += dealt
        let tg = targets(for: seat)
        let group = dealt.compactMap { t -> (Entity, Transform)? in
            guard let e = entities[t.id], let tr = tg[t.id] else { return nil }
            return (e, tr)
        }
        guard !group.isEmpty else { return }
        let helper = await handOver(seat, group.map(\.0))
        let from = group.reduce(SIMD3<Float>()) { $0 + $1.0.position } / Float(group.count)
        await reach(seat, to: from, hurry: 0.74)
        if let helper { relax(helper) }
        if isFirstPerson(seat) { layout(seat, duration: 0.3, skip: Set(dealt.map(\.id))) }          // 手牌居中：多了四张，先到的要一起挪
        SoundEngine.shared.play(.tileSlide, seat: seat)
        person(seat)?.setRoll(1, 0.5)
        await carry(seat, tiles: group, arc: 0.045, duration: pace(seat, from, group[0].1.translation) * 0.78)
        SoundEngine.shared.play(.clack, seat: seat, volume: 0.35)
        relax(seat)
    }

    /// 理牌：每个人（包括本家）都真的一张张抽出来，插到该在的位置。
    func sortHand(seat: Int) {
        settle(seat)
        let before = seats[seat].hand + (seats[seat].drawn.map { [$0] } ?? [])
        seats[seat].drawn = nil
        let after = before.sortedForHand(wildcard: wildKind)
        seats[seat].hand = after
        guard let c = person(seat), before.map(\.id) != after.map(\.id) else {
            layout(seat, duration: 0.25)
            return
        }
        let tg = targets(for: seat)
        let slots = after.compactMap { tg[$0.id] }
        guard slots.count == after.count else { layout(seat); return }
        var order = before.map(\.id)
        let want = Dictionary(uniqueKeysWithValues: after.enumerated().map { ($1.id, $0) })
        fiddled[seat] = Set(order)
        let up = SIMD3<Float>(0, 0.05, 0)
        gesture(seat) { [weak self] in
            guard let self else { return }
            let mine = seat == self.humanSeat
            if chance(0.5) {                                        // 先两手把牌往中间一拢
                for side in 0..<2 { c.setGrip(side, 0.2) }
                let (x0, x1) = rackSpan(seat)
                animator.launch(c.effectors[0], to: Transform(translation: world(seat, [x0 - 0.02, 0.034, 0.41], Self.upright).translation), duration: 0.3, arc: 0.02, ease: .reach)
                await animator.move(c.effectors[1], to: Transform(translation: world(seat, [x1 + 0.02, 0.034, 0.41], Self.upright).translation), duration: 0.32, arc: 0.02, ease: .reach)
                if Task.isCancelled { return }
            }
            for step in 0..<(mine ? 11 : 9) {
                let hurry = 0.62 - 0.02 * Double(step)              // 越理越顺手
                guard let i = order.indices.max(by: { abs(want[order[$0]]! - $0) < abs(want[order[$1]]! - $1) }),
                      case let j = want[order[i]]!, i != j, let e = self.entities[order[i]] else { break }
                let side = i < order.count / 2 ? 0 : 1
                await self.reach(seat, side: side, to: e.position, arc: 0.005, hurry: hurry)
                if Task.isCancelled { return }
                let id = order.remove(at: i)
                order.insert(id, at: j)
                var lift = e.transform
                lift.translation += up
                await self.carry(seat, side: side, tile: e, to: lift, duration: 0.09, arc: 0, look: false)
                if Task.isCancelled { return }
                for (k, o) in order.enumerated() where o != id { if let oe = self.entities[o] { self.animator.launch(oe, to: slots[k], duration: 0.24) } }
                var over = slots[j]
                over.translation += up
                await self.carry(seat, side: side, tile: e, to: over, arc: 0.004)
                if Task.isCancelled { return }
                await self.carry(seat, side: side, tile: e, to: slots[j], duration: 0.11, arc: 0, ease: .hit)
                if Task.isCancelled { return }
                SoundEngine.shared.play(.clack, seat: seat, volume: 0.22)
                c.setGrip(side, 0.3)
            }
            self.fiddled[seat] = []
            self.layout(seat, duration: 0.3)
            self.relax(seat, side: 0)
            self.relax(seat, side: 1)
        }
    }

    /// 等大家把牌理完再开打（最多等一会儿）。
    func waitForSorting(_ longest: TimeInterval = 6.5) async {
        let end = animator.time + longest
        while animator.time < end, gestures.contains(where: { $0 != nil }), !Task.isCancelled { await animator.wait(0.12) }
    }

    // MARK: 摸牌、想牌、出牌

    func animateDraw(seat: Int, tile: Tile) async {
        settle(seat)
        if let before = seats[seat].drawn { seats[seat].hand.append(before); drawnOnTop.remove(before.id) }     // 连着补花、开杠：上一张先并进手牌
        seats[seat].drawn = tile
        guard let e = entities[tile.id], let tr = targets(for: seat)[tile.id] else { return }
        attract(e.position, except: seat)
        let helper = await handOver(seat, [e])
        await reach(seat, to: e.position)
        if let helper { relax(helper) }
        SoundEngine.shared.play(.tileSlide, seat: seat)
        guard let c = person(seat) else { await animator.move(e, to: tr, duration: 0.3); return }
        let first = isFirstPerson(seat), q = Self.seatRotation(seat), slow = c.habit.tempo
        func at(_ p: SIMD3<Float>, _ r: simd_quatf) -> Transform { world(seat, p, r) }
        func ax(_ a: Float, _ v: SIMD3<Float>) -> simd_quatf { simd_quatf(angle: a, axis: v) }
        let x = q.inverse.act(tr.translation).x
        c.setRoll(1, 0.55)
        switch drawStyle(seat) {
        case .examine:                                  // 拿到眼前看一眼再放
            let hold = first ? at([Float.random(in: 0.05...0.11), 0.105, 0.43], ax(-0.62, [1, 0, 0]) * ax(Float.random(in: -0.12...0.12), [0, 0, 1]))
                             : at([Float.random(in: 0.06...0.15), Float.random(in: 0.062...0.09), Float.random(in: 0.35...0.385)], ax(Float.random(in: 0.25...0.6), [1, 0, 0]) * ax(Float.random(in: -0.15...0.15), [0, 0, 1]))
            await carry(seat, tile: e, to: hold, arc: 0.03)
            c.setGrip(1, 0.8)
            await animator.wait(Double.random(in: 0.10...0.34) * slow)
            c.setGrip(1, 1)
            await carry(seat, tile: e, to: tr, arc: 0.006)
        case .straight:
            await carry(seat, tile: e, to: tr, arc: 0.04)
        case .feel:                                     // 盲摸：牌扣在手里，拇指搓牌面，搓明白了才翻
            await carry(seat, tile: e, to: at([Float.random(in: 0.08...0.14), 0.050, 0.345], ax(Float.random(in: -0.25...0.25), [0, 1, 0]) * Self.faceDown), arc: 0.035)
            c.setPosture(0.05, seconds: 0.8)
            for _ in 0..<Int.random(in: 2...4) {
                c.setGrip(1, 0.72)
                await animator.wait(0.09 * slow)
                c.setGrip(1, 1)
                await animator.wait(0.08 * slow)
            }
            if chance(0.35) { c.setMood(chance(0.5) ? 0.6 : -0.4, seconds: 1.5) }
            await carry(seat, tile: e, to: tr, arc: 0.028)
        case .peek:                                     // 先扣在面前，掀起一角偷看
            let flat = at([Float.random(in: 0.02...0.10), Dim.tileD / 2 + 0.0004, 0.335], ax(Float.random(in: -0.15...0.15), [0, 1, 0]) * Self.faceDown)
            await carry(seat, tile: e, to: flat, arc: 0.035)
            SoundEngine.shared.play(.clack, seat: seat, volume: 0.35)
            c.setPosture(0.10, seconds: 1.2)
            var tilt = flat
            tilt.translation += q.act([0, 0.013, 0.004])
            tilt.rotation = q * ax(-0.62, [1, 0, 0]) * q.inverse * flat.rotation
            await carry(seat, tile: e, to: tilt, duration: 0.18, arc: 0)
            await animator.wait(Double.random(in: 0.18...0.42) * slow)
            await carry(seat, tile: e, to: tr, arc: 0.03)
        case .tap:                                      // 放之前在桌上磕一下
            await carry(seat, tile: e, to: at([x + 0.01, 0.040, 0.36], Self.upright), arc: 0.035)
            for k in 0..<Int.random(in: 1...2) {
                await carry(seat, tile: e, to: at([x + 0.01, Dim.tileH / 2 + 0.0005, 0.36], Self.upright), duration: 0.075, arc: 0, look: false, ease: .hit)
                SoundEngine.shared.play(.clack, seat: seat, volume: k == 0 ? 0.6 : 0.4)
                await carry(seat, tile: e, to: at([x + 0.01, 0.036, 0.365], Self.upright), duration: 0.09, arc: 0, look: false, ease: .easeOut)
            }
            await carry(seat, tile: e, to: tr, arc: 0.004)
        case .onTop:                                    // 横搁在手牌上面，先不插
            drawnOnTop.insert(tile.id)
            await carry(seat, tile: e, to: targets(for: seat)[tile.id] ?? tr, arc: 0.045)
        case .slam:                                     // 重重一放
            var up = tr
            up.translation.y += 0.05
            await carry(seat, tile: e, to: up, arc: 0.03)
            await carry(seat, tile: e, to: tr, duration: 0.07, arc: 0, ease: .hit)
            SoundEngine.shared.play(.clack, seat: seat, volume: 0.7)
        }
        SoundEngine.shared.play(.clack, seat: seat, volume: 0.25)
        if first { relax(seat); return }
        // 手不急着收，还搭在牌上
        c.setGrip(1, 0.5)
        c.setRoll(1, 0.25)
        c.lookTarget = world(seat, [Float.random(in: -0.2...0.05), 0.03, 0.39], Self.upright).translation
        animator.launch(c.effectors[1], to: Transform(translation: e.position + q.act([0.012, 0.030, 0.022])), duration: 0.22)
    }

    /// 想牌：眼睛扫自己的牌，手指点点这张、拨拨那张；想久了会托腮。
    func think(seat: Int, seconds: TimeInterval) async {
        guard let c = person(seat), !isFirstPerson(seat), seconds > 0.45 else {
            await animator.wait(seconds)
            return
        }
        let end = animator.time + seconds
        func left() -> Double { end - animator.time }
        let ids = seats[seat].hand.map(\.id)
        func row(_ id: Int) -> SIMD3<Float>? { targets(for: seat)[id]?.translation }
        if seconds > 1.5, chance(0.45) {
            let side = chance(0.75) ? 0 : 1
            c.setGrip(side, 0.15)
            c.setRaise(side, 1)
            while left() > 0.5 {
                c.lookTarget = chance(0.7) ? ids.randomElement().flatMap(row) : world(seat, [Float.random(in: -0.1...0.1), 0, Float.random(in: -0.1...0.15)], Self.upright).translation
                await animator.wait(min(left() - 0.3, Double.random(in: 0.5...0.9)))
            }
            c.setRaise(side, 0)
        } else {
            var hand = 1
            var k = ids.isEmpty ? 0 : Int.random(in: 0..<ids.count)
            while left() > 0.45, !ids.isEmpty {
                guard let p = row(ids[k]), let e = entities[ids[k]] else { break }
                c.lookTarget = p
                let side = Self.seatRotation(seat).inverse.act(p).x < -0.10 ? 0 : 1
                if side != hand { relax(seat, side: hand); hand = side; c.lookTarget = p }
                let h = c.effectors[side], to = p + Self.seatRotation(seat).act([0.004, 0.036, 0.012])
                let t = pace(seat, h.position, to) * 0.9
                c.setGrip(side, 0.6)
                await animator.move(h, to: Transform(translation: to), duration: t, arc: 0.012, ease: .reach)
                if chance(0.5), left() > 0.35 {                 // 抽起一点又按回去
                    fiddled[seat].insert(ids[k])
                    var up = e.transform
                    up.translation.y = p.y + Float.random(in: 0.005...0.010)
                    c.setGrip(side, 0.95)
                    animator.launch(h, to: Transform(translation: to + [0, 0.007, 0]), duration: 0.12)
                    await animator.move(e, to: up, duration: 0.12)
                    await animator.wait(min(max(0, left() - 0.1), Double.random(in: 0.05...0.25)))
                    up.translation.y = p.y
                    await animator.move(e, to: up, duration: 0.09)
                    fiddled[seat].remove(ids[k])
                } else {
                    await animator.wait(min(max(0, left()), Double.random(in: 0.08...0.35)))
                }
                k = max(0, min(ids.count - 1, k + Int.random(in: -4...4)))
            }
            if hand == 0 { relax(seat, side: 0) }
        }
        if left() > 0 { await animator.wait(left()) }
    }

    func animateDiscard(seat: Int, tile: Tile) async {
        settle(seat)
        var m = seats[seat]
        var insert: Tile?                                   // 打的是手里的牌 → 刚摸的那张要插进去
        if m.drawn?.id == tile.id {
            m.drawn = nil
        } else {
            m.hand.removeAll { $0.id == tile.id }
            if let d = m.drawn {
                m.hand.append(d)
                m.drawn = nil
                insert = d
            }
            m.hand = m.hand.sortedForHand(wildcard: wildKind)
        }
        drawnOnTop.remove(tile.id)
        let final = placeDiscard(seat: seat, index: m.discards.count, across: sideways.remove(seat) != nil)          // 立直宣言牌横着放
        discardPlacement[tile.id] = final
        m.discards.append(tile)
        if selected == tile.id { selected = nil }
        guard let e = entities[tile.id] else { seats[seat] = m; return }
        let first = isFirstPerson(seat), c = person(seat)
        let q = Self.seatRotation(seat), top = Dim.tableY, big = final.scale.x, half = Dim.tileD * big / 2 + 0.0003
        func ax(_ a: Float, _ v: SIMD3<Float>) -> simd_quatf { simd_quatf(angle: a, axis: v) }
        func local(_ r: simd_quatf) -> simd_quatf { q * r * q.inverse * final.rotation }          // 在落点姿势上再转一点
        func clack(_ v: Float) { SoundEngine.shared.play(.clack, seat: seat, volume: v) }
        let style = discardStyle(seat)

        // 犹豫：先抽出一张，又塞回去，再换一张
        if style == .hesitate, let other = m.hand.filter({ $0.id != tile.id }).randomElement(), let oe = entities[other.id], let slot = targets(for: seat)[other.id] {
            fiddled[seat].insert(other.id)
            await reach(seat, to: oe.position, arc: 0.008, hurry: 0.85)
            var up = slot
            up.translation += q.act([0, 0.022, -0.004])
            await carry(seat, tile: oe, to: up, duration: 0.14, arc: 0, look: false, ease: .easeOut)
            await animator.wait(Double.random(in: 0.18...0.45))
            await carry(seat, tile: oe, to: slot, duration: 0.14, arc: 0, look: false)
            clack(0.2)
            fiddled[seat].remove(other.id)
        }

        await reach(seat, to: e.position, arc: 0.008, hurry: first ? 0.75 : 0.9)
        c?.setRoll(1, 0.2)
        var lift = e.transform
        lift.translation += q.act([0, Float.random(in: 0.026...0.04), Float.random(in: -0.012...0.002)])
        lift.rotation = q * ax(-0.35, [1, 0, 0])
        await carry(seat, tile: e, to: lift, duration: 0.11, arc: 0, look: false, ease: .easeOut)
        c?.setAim(final.translation, side: 1)
        seats[seat] = m                                     // 离手了才亮牌面：打出去之前别人看不到是什么

        switch style {
        case .slap:                                         // 拍：举高，“啪”地按下去
            var above = final
            above.translation += q.act([Float.random(in: -0.01...0.01), Float.random(in: 0.055...0.085), 0.018])
            above.rotation = q * ax(Float.random(in: -0.1...0.1), [0, 1, 0]) * ax(-1.15, [1, 0, 0])
            await carry(seat, tile: e, to: above, arc: 0.025)
            await carry(seat, tile: e, to: final, duration: 0.085, arc: 0, ease: .hit)
            clack(1.15)
            c?.setGrip(1, 0.15)
            if !first { await animator.wait(Double.random(in: 0.05...0.14)) }
        case .flick, .spin:                                 // 甩：贴着桌面滑出去；旋：滑的时候打着转
            var go = final
            go.translation += q.act([Float.random(in: -0.008...0.008), 0, Float.random(in: 0.045...0.07)])
            go.rotation = local(ax(Float.random(in: -0.3...0.3), [0, 1, 0]))
            await carry(seat, tile: e, to: go, arc: 0.03)
            clack(0.75)
            SoundEngine.shared.play(.tileSlide, seat: seat, volume: 0.5)
            c?.setGrip(1, 0)
            if let h = c?.effectors[1] {        // 手顺势往前带一点，抬起来
                animator.launch(h, to: Transform(translation: h.position + q.act([0.006, 0.022, -0.022])), duration: 0.16, ease: .easeOut)
            }
            if style == .spin { await whirl(e, from: go, to: final, turns: Bool.random() ? 1 : -1, seat: seat, seconds: 0.42) }
            else { await animator.move(e, to: final, duration: 0.24, ease: .easeOut) }
        case .toss:                                         // 抛：手在半路松开，牌飞过去，落桌弹一下
            let from = Transform(scale: final.scale, rotation: q * ax(-0.75, [1, 0, 0]) * ax(Float.random(in: -0.2...0.2), [0, 0, 1]),
                                 translation: simd_mix(lift.translation, final.translation, [0.42, 0.42, 0.42]) * [1, 0, 1] + [0, top + Float.random(in: 0.085...0.115), 0])
            await carry(seat, tile: e, to: from, duration: 0.20, arc: 0.012, ease: .easeInOut)
            c?.setGrip(1, 0)
            if let h = c?.effectors[1] { animator.launch(h, to: Transform(translation: h.position + q.act([0, 0.02, -0.05])), duration: 0.2, ease: .easeOut) }
            var land = final
            land.translation += q.act([Float.random(in: -0.006...0.006), 0, Float.random(in: 0.012...0.022)])
            land.rotation = local(ax(Float.random(in: -0.25...0.25), [0, 1, 0]))
            await animator.move(e, to: land, duration: 0.17, arc: 0.014, ease: .hit)
            clack(1.0)
            var bounce = simd_mixTransform(land, final, 0.5)
            bounce.translation.y += 0.007
            bounce.rotation = q * ax(Float.random(in: -0.14...0.14), [1, 0, 0]) * q.inverse * bounce.rotation
            await animator.move(e, to: bounce, duration: 0.06, ease: .easeOut)
            await animator.move(e, to: final, duration: 0.09, ease: .hit)
            clack(0.35)
        case .push:                                         // 推：先搁在牌墙里侧，再用指尖慢慢推到位
            var near = final
            near.translation += q.act([Float.random(in: -0.006...0.006), 0, Float.random(in: 0.05...0.075)])
            near.rotation = local(ax(Float.random(in: -0.1...0.1), [0, 1, 0]))
            await carry(seat, tile: e, to: near, arc: 0.036)
            clack(0.5)
            c?.setGrip(1, 0.45)
            SoundEngine.shared.play(.tileSlide, seat: seat, volume: 0.45)
            await carry(seat, tile: e, to: final, duration: Double.random(in: 0.24...0.34), arc: 0, ease: .easeInOut)
        case .topple:                                       // 立着磕在桌上，手指一拨，倒下去
            var stand = final
            stand.translation = final.translation + q.act([0, Dim.tileH * big / 2 - half, Dim.tileH * big / 2 - half])
            stand.rotation = local(ax(.pi / 2, [1, 0, 0]))
            await carry(seat, tile: e, to: stand, arc: 0.036)
            clack(0.6)
            await animator.wait(Double.random(in: 0.05...0.16))
            c?.setGrip(1, 0.1)
            await hinge(e, from: stand, to: final, seat: seat, seconds: 0.17)
            clack(0.9)
        case .flip:                                         // 扣着放下，再用手指翻过来
            var down = final
            down.translation += q.act([0, 0, 0.012])
            down.rotation = q * ax(Float.random(in: -0.12...0.12), [0, 1, 0]) * Self.faceDown
            await carry(seat, tile: e, to: down, arc: 0.036)
            clack(0.6)
            c?.setRoll(1, 0.85)
            await animator.wait(Double.random(in: 0.03...0.12))
            await carry(seat, tile: e, to: final, duration: 0.22, arc: 0.028, ease: .easeInOut)
            clack(0.75)
        case .knock:                                        // 在桌边磕两下，再送出去
            for k in 0..<2 {
                var hit = lift
                hit.translation = world(seat, [q.inverse.act(lift.translation).x + 0.004 * Float(k), Dim.tileH / 2 + 0.001, 0.345], Self.upright).translation
                hit.rotation = q * ax(-0.12, [1, 0, 0])
                await carry(seat, tile: e, to: hit, duration: k == 0 ? 0.13 : 0.08, arc: 0.004, ease: .hit)
                clack(0.55)
                hit.translation.y += 0.02
                await carry(seat, tile: e, to: hit, duration: 0.08, arc: 0, look: false, ease: .easeOut)
            }
            await carry(seat, tile: e, to: final, arc: 0.03)
            clack(0.85)
        case .place, .hesitate:                             // 放：稳稳搁下，用指尖推正
            var near = final
            near.translation += q.act([Float.random(in: -0.005...0.005), 0, Float.random(in: 0.010...0.022)])
            near.rotation = local(ax(Float.random(in: -0.14...0.14), [0, 1, 0]))
            await carry(seat, tile: e, to: near, arc: 0.042)
            clack(0.85)
            c?.setGrip(1, 0.7)
            await carry(seat, tile: e, to: final, duration: 0.14, arc: 0, ease: .easeOut)
        }
        attract(final.translation, except: seat)

        // 收尾不占用牌局时间：别人已经可以伸手摸牌了
        if let d = insert { drawnOnTop.remove(d.id) }
        guard let d = insert, c != nil else {
            relax(seat)
            layout(seat, duration: 0.28)
            return
        }
        fiddled[seat] = [d.id]
        layout(seat, duration: 0.34)
        gesture(seat) { [weak self] in
            guard let self, let de = self.entities[d.id], let slot = self.targets(for: seat)[d.id] else { return }
            await self.reach(seat, to: de.position, arc: 0.01)
            if Task.isCancelled { return }
            if simd_length(de.position - slot.translation) > Dim.tileW * 0.8 {
                var up = de.transform, over = slot
                up.translation.y += 0.048
                over.translation.y += 0.048
                await self.carry(seat, tile: de, to: up, duration: 0.11, arc: 0, look: false)
                if Task.isCancelled { return }
                await self.carry(seat, tile: de, to: over, arc: 0.004)
                if Task.isCancelled { return }
            }
            await self.carry(seat, tile: de, to: slot, duration: 0.13, arc: 0, ease: .hit)
            if Task.isCancelled { return }
            SoundEngine.shared.play(.clack, seat: seat, volume: 0.22)
            self.fiddled[seat] = []
            self.relax(seat)
        }
    }

    /// 平移的同时原地转整圈。
    private func whirl(_ e: Entity, from: Transform, to: Transform, turns: Float, seat: Int, seconds: Double) async {
        let t0 = animator.time
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var done = false
            animator.every { now in
                guard !done else { return false }
                let t = Float(min(1, (now - t0) / seconds)), k = 1 - (1 - t) * (1 - t)
                e.position = simd_mix(from.translation, to.translation, SIMD3(repeating: k))
                e.orientation = simd_quatf(angle: (1 - k) * turns * -2 * .pi, axis: [0, 1, 0]) * simd_slerp(from.rotation, to.rotation, k)
                if t >= 1 { done = true; e.transform = to; cont.resume(); return false }
                return true
            }
        }
    }
    /// 绕着底边倒下（越倒越快）。
    private func hinge(_ e: Entity, from: Transform, to: Transform, seat: Int, seconds: Double) async {
        let t0 = animator.time, q = Self.seatRotation(seat), H = Dim.tileH * to.scale.x, D = Dim.tileD * to.scale.x
        let pivot = from.translation + q.act([0, -H / 2, -D / 2])          // 靠里的底边
        let arm = from.translation - pivot, end = pivot + q.act([0, D / 2 + 0.0003, -H / 2])
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var done = false
            animator.every { now in
                guard !done else { return false }
                let t = Float(min(1, (now - t0) / seconds)), a = -t * t * .pi / 2
                let r = q * simd_quatf(angle: a, axis: [1, 0, 0]) * q.inverse
                e.position = pivot + r.act(arm) + (to.translation - end) * t
                e.orientation = r * from.rotation
                if t >= 1 { done = true; e.transform = to; cont.resume(); return false }
                return true
            }
        }
    }

    // MARK: 各地玩法的特有动作

    /// 牌墙里翻开一张指示牌（宝牌、开金、赖子、翻鸡）：离得最近的人伸手翻。
    /// aside = 翻到的不算数（花牌），挪到牌墙外侧放着。
    func animateIndicator(_ tile: Tile, aside: Bool = false) async {
        guard let e = entities[tile.id] else { return }
        let p = e.position
        let s = (0..<4).max { Self.seatRotation($0).inverse.act(p).z < Self.seatRotation($1).inverse.act(p).z } ?? 0
        settle(s)
        await reach(s, side: Self.seatRotation(s).inverse.act(p).x < 0 ? 0 : 1, to: p, hurry: 0.9)
        openIDs.insert(tile.id)
        facesDirty = true
        var up = e.transform
        up.rotation = Self.seatRotation(s) * Self.faceUp
        if aside { let q = Self.seatRotation(s), l = q.inverse.act(p); up.translation = q.act([l.x, 0, 0.346]) + [0, Dim.tableY + Dim.tileD / 2 + 0.0003, 0] }
        await animator.move(e, to: up, duration: 0.28, arc: 0.045)
        SoundEngine.shared.play(.clack, seat: s, volume: 0.8)
        for side in 0..<2 { relax(s, side: side) }
        await animator.wait(0.45)
    }

    /// 立直：下一张横着打，点棒放到桌子中间。
    func animateReady(seat: Int, stick: Bool) async {
        guard stick else { return }
        sideways.insert(seat)
        settle(seat)
        var white = PhysicallyBasedMaterial(), red = PhysicallyBasedMaterial()
        white.baseColor = .init(tint: UIColor(white: 0.85, alpha: 1)); white.roughness = .init(floatLiteral: 0.3)
        red.baseColor = .init(tint: UIColor(red: 0.7, green: 0.04, blue: 0.05, alpha: 1))
        let bar = ModelEntity(mesh: .generateBox(width: 0.078, height: 0.004, depth: 0.007, cornerRadius: 0.0018), materials: [white])
        let dot = ModelEntity(mesh: .generateCylinder(height: 0.0044, radius: 0.0019), materials: [red])
        bar.addChild(dot)
        receiveLight(bar)
        bar.components.set(GroundingShadowComponent(castsShadow: true))
        sticks.addChild(bar)
        bar.transform = world(seat, [0.30, 0.02, 0.38], Self.upright)
        await reach(seat, to: bar.position, hurry: 0.8)
        await carry(seat, tile: bar, to: world(seat, [0, 0.0035, 0.097], Self.upright), arc: 0.05)
        SoundEngine.shared.play(.clack, seat: seat, volume: 0.35)
    }

    func animateFlower(seat: Int, tile: Tile) async {
        settle(seat)
        seats[seat].hand.removeAll { $0.id == tile.id }
        if seats[seat].drawn?.id == tile.id { seats[seat].drawn = nil }
        seats[seat].flowers.append(tile)
        if let e = entities[tile.id], let tr = targets(for: seat)[tile.id] {
            await reach(seat, side: 0, to: e.position, hurry: 0.85)
            await carry(seat, side: 0, tile: e, to: tr, arc: 0.03)
            SoundEngine.shared.play(.clack, seat: seat, volume: 0.7)
            relax(seat, side: 0)
        }
        layout(seat)
    }

    // MARK: 吃碰杠

    func animateClaim(seat: Int, meld: Meld, from: Int) async {
        settle(seat)
        if let c = meld.claimed { seats[from].discards.removeAll { $0.id == c.id } }
        for t in meld.tiles {
            seats[seat].hand.removeAll { $0.id == t.id }
            if seats[seat].drawn?.id == t.id { seats[seat].drawn = nil }
        }
        seats[seat].melds.append(meld)
        let tg = targets(for: seat)
        let own = meld.tiles.filter { $0.id != meld.claimed?.id }.compactMap { t -> (Entity, Transform)? in
            guard let e = entities[t.id], let tr = tg[t.id] else { return nil }
            return (e, tr)
        }
        // 先把自己的两张推倒亮出来，摆到右手边
        if !own.isEmpty {
            let mid = own.reduce(SIMD3<Float>()) { $0 + $1.0.position } / Float(own.count)
            await reach(seat, to: mid, arc: 0.01, hurry: 0.85)
            await carry(seat, tiles: own, arc: 0.018)
            SoundEngine.shared.play(.clack, seat: seat, volume: 0.8)
        }
        // 左手同时把剩下的牌拢齐
        if let c = person(seat), !isFirstPerson(seat) {
            c.setGrip(0, 0.5)
            animator.launch(c.effectors[0], to: Transform(translation: world(seat, [-0.30, 0.05, 0.40], Self.upright).translation), duration: 0.34, arc: 0.02, ease: .reach)
        }
        layout(seat, duration: 0.34, skip: Set(meld.tiles.map(\.id)))
        // 再伸手去别人河里拿那张
        if let c = meld.claimed, let ce = entities[c.id], let ctr = tg[c.id] {
            attract(ctr.translation, except: seat)
            await reach(seat, to: ce.position, arc: 0.04)
            discardPlacement.removeValue(forKey: c.id)
            await carry(seat, tile: ce, to: ctr, arc: 0.045)
            SoundEngine.shared.play(.clack, seat: seat)
            if let p = person(seat), !isFirstPerson(seat) {     // 顺手推齐
                animator.launch(p.effectors[1], to: grip(ctr.translation + Self.seatRotation(seat).act([0.02, -0.004, 0])), duration: 0.12)
                await animator.wait(0.12)
            }
        }
        relax(seat)
        relax(seat, side: 0, delay: 0.08)
        layout(seat)
        layout(from)
    }

    func animateKong(seat: Int, meld: Meld) async {
        settle(seat)
        for t in meld.tiles {
            seats[seat].hand.removeAll { $0.id == t.id }
            if seats[seat].drawn?.id == t.id { seats[seat].drawn = nil }
        }
        if !meld.isConcealed, let i = seats[seat].melds.firstIndex(where: { $0.baseKind == meld.baseKind }) {
            seats[seat].melds[i] = meld
        } else {
            seats[seat].melds.append(meld)
        }
        let tg = targets(for: seat)
        // 补杠只动一张；暗杠分两把搬
        let moving = meld.tiles.compactMap { t -> (Entity, Transform)? in
            guard let e = entities[t.id], let tr = tg[t.id], distance(e.transform, tr) > 0.01 else { return nil }
            return (e, tr)
        }
        for part in moving.count > 2 ? [Array(moving.prefix(2)), Array(moving.dropFirst(2))] : [moving] where !part.isEmpty {
            let mid = part.reduce(SIMD3<Float>()) { $0 + $1.0.position } / Float(part.count)
            await reach(seat, to: mid, arc: 0.01, hurry: 0.85)
            await carry(seat, tiles: part, arc: 0.03)
            SoundEngine.shared.play(.clack, seat: seat)
        }
        relax(seat)
        layout(seat)
    }

    func animateExchange(given: [Int: [Tile]], offset: Int) async {
        // 各人把三张牌扣着推到桌子中间，再滑给对应的人
        for (s, ts) in given {
            settle(s)
            for t in ts {
                seats[s].hand.removeAll { $0.id == t.id }
                if seats[s].drawn?.id == t.id { seats[s].drawn = nil }
            }
            let group = ts.enumerated().compactMap { k, t in
                entities[t.id].map { ($0, world(s, [Float(k - 1) * Dim.tileW, Dim.tileD / 2, 0.19], Self.faceDown)) }
            }
            Task { [weak self] in
                guard let self, !group.isEmpty else { return }
                await self.reach(s, to: group[group.count / 2].0.position, arc: 0.01)
                self.layout(s)
                await self.carry(s, tiles: group, arc: 0.018)
                SoundEngine.shared.play(.tileSlide, seat: s)
                self.relax(s)
            }
        }
        await animator.wait(1.5)
        for (s, ts) in given {
            let to = (s + offset) % 4
            seats[to].hand += ts
        }
        for s in 0..<4 {
            seats[s].hand = seats[s].hand.sortedForHand(wildcard: wildKind)
            if let c = person(s), !isFirstPerson(s) {           // 伸手把换来的牌收进来
                let h = c.effectors[1]
                c.setGrip(1, 0.6)
                animator.launch(h, to: Transform(translation: world(s, [0.02, 0.05, 0.34], Self.upright).translation), duration: 0.3, ease: .reach)
            }
            layout(s, duration: 0.5, arc: 0.02)
        }
        SoundEngine.shared.play(.tileSlide, seat: 0)
        await animator.wait(0.55)
        for s in 0..<4 { relax(s) }
    }

    // MARK: 胡牌、抓马

    /// 胡牌：先把胡的那张亮出来，再双手把手牌“推倒”。血战不推，手牌扣到局末。
    func animateWin(_ record: WinRecord) async {
        let s = record.seat
        settle(s)
        if let from = record.fromSeat {
            settle(from)
            seats[from].discards.removeAll { $0.id == record.tile.id }
            seats[from].hand.removeAll { $0.id == record.tile.id }   // 抢杠
            if seats[from].drawn?.id == record.tile.id { seats[from].drawn = nil }
            layout(from)
        }
        var m = seats[s]
        var all = m.hand + (m.drawn.map { [$0] } ?? [])
        all.removeAll { $0.id == record.tile.id }
        m.hand = all.sortedForHand(wildcard: wildKind)
        m.drawn = nil
        m.winTiles.append(record.tile)
        seats[s] = m
        smile(s, from: record.fromSeat)
        if let e = entities[record.tile.id], let tr = targets(for: s)[record.tile.id] {
            await reach(s, to: e.position, arc: 0.03, hurry: 0.85)
            var up = tr
            up.translation.y += 0.07
            await carry(s, tile: e, to: up, arc: 0.03)
            await carry(s, tile: e, to: tr, duration: 0.09, arc: 0, ease: .hit)
            SoundEngine.shared.play(.clack, seat: s, volume: 1.2)
        }
        attract(world(s, [0, 0, 0.38], Self.upright).translation, except: s)
        if quietWins { layout(s); relax(s); await animator.wait(0.25); return }
        // 两只手扶住整排牌，往前一推，“啪”地亮出来
        if let c = person(s) {
            let (x0, x1) = rackSpan(s), l = x0 + 0.09, r = max(l + 0.12, min(0.30, x1 - 0.03))
            for side in 0..<2 { c.setGrip(side, 0.25) }
            c.lookTarget = world(s, [-0.05, 0, 0.39], Self.upright).translation
            animator.launch(c.effectors[0], to: Transform(translation: c.world([l, Dim.tableY + 0.045, 0.425])), duration: 0.32, arc: 0.03, ease: .reach)
            await animator.move(c.effectors[1], to: Transform(translation: c.world([r, Dim.tableY + 0.045, 0.425])), duration: 0.34, arc: 0.03, ease: .reach)
            animator.launch(c.effectors[0], to: Transform(translation: c.world([l, Dim.tableY + 0.02, 0.36])), duration: 0.24, ease: .easeOut)
            animator.launch(c.effectors[1], to: Transform(translation: c.world([r, Dim.tableY + 0.02, 0.36])), duration: 0.24, ease: .easeOut)
        }
        seats[s].revealed = true
        layout(s, duration: 0.26, arc: 0.008)
        await animator.wait(0.24)
        SoundEngine.shared.play(.pushDown, seat: s)
        await animator.wait(0.25)
        relax(s, side: 0)
        relax(s, side: 1, delay: 0.1)
    }

    /// 抓马：从牌墙里一张张抓出来，在赢家面前翻开，中的往前推出一截。
    func animateHorses(_ list: [Tile], hits: [Tile], seat: Int, onReveal: (Tile) -> Void) async {
        settle(seat)
        let hitIDs = Set(hits.map(\.id))
        let lie = Dim.tileD / 2 + 0.0003 + (seats[seat].discards.count > 6 ? Dim.tileD * Self.riverScale + 0.0003 : 0)          // 河里摆到第二排了，就搁在河牌上面
        for (k, t) in list.enumerated() {
            guard let e = entities[t.id] else { continue }
            let x = (Float(k) - Float(list.count - 1) / 2) * (Dim.tileW + 0.005)
            let down = world(seat, [x, lie, 0.245], Self.faceDown)
            attract(down.translation, except: seat)
            let helper = await handOver(seat, [e])
            await reach(seat, to: e.position, hurry: 0.85)
            if let helper { relax(helper) }
            SoundEngine.shared.play(.tileSlide, seat: seat)
            await carry(seat, tile: e, to: down, arc: 0.05)
            horses.append(t)
            let hit = hitIDs.contains(t.id)
            let up = world(seat, [x, lie, hit ? 0.225 : 0.245], Self.faceUp)
            person(seat)?.setRoll(1, 0.8)
            await animator.move(e, to: up, duration: 0.26, arc: 0.045)
            person(seat)?.setRoll(1, 0)
            SoundEngine.shared.play(.clack, seat: seat)
            if hit { horseHits.insert(t.id) }
            onReveal(t)
            await animator.wait(hit ? 0.5 : 0.25)
        }
        relax(seat)
    }

    // MARK: 闲着时的小动作

    /// 没轮到自己时：敲手指、拢牌、换个姿势、托腮、往后靠。每帧调用，到点才动。
    func fidget(_ now: TimeInterval) {
        for s in 0..<characters.count where now >= nextFidget[s] {
            let h = characters[s].habit
            nextFidget[s] = now + Double.random(in: 3...9) / h.fidget
            guard s != turnNow, gestures[s] == nil, now - lastAction[s] > 1.3, !isFirstPerson(s),
                  !seats[s].revealed, !seats[s].hand.isEmpty else { continue }
            doFidget(s)
        }
    }

    private func doFidget(_ s: Int) {
        let c = characters[s]
        // 理牌还是自己够，挠头、摸脸、活动脖子用真人动作
        if let p = c.performer, Float.random(in: 0...1) > 0.34 { if p.handsFree { p.bit() }; return }
        switch Float.random(in: 0...1) {
        case ..<0.24:                                           // 手指轮流敲桌子
            let side = Int.random(in: 0...1)
            gesture(s) { [weak self] in
                for _ in 0..<Int.random(in: 2...5) {
                    c.setGrip(side, 0.28)
                    await self?.animator.wait(0.10)
                    c.setGrip(side, 0)
                    await self?.animator.wait(0.13)
                    if Task.isCancelled { return }
                }
            }
        case ..<0.48:                                           // 两手把牌拢齐
            let (x0, x1) = rackSpan(s)
            gesture(s) { [weak self] in
                guard let self else { return }
                c.lookTarget = c.world([(x0 + x1) / 2, Dim.tableY + 0.02, 0.39])
                for side in 0..<2 { c.setGrip(side, 0.25); c.setRoll(side, 0.9) }
                self.animator.launch(c.effectors[0], to: Transform(translation: c.world([x0 - 0.035, Dim.tableY + 0.035, 0.41])), duration: 0.55, arc: 0.02, ease: .reach)
                await self.animator.move(c.effectors[1], to: Transform(translation: c.world([x1 + 0.035, Dim.tableY + 0.035, 0.41])), duration: 0.6, arc: 0.02, ease: .reach)
                if Task.isCancelled { return }
                self.animator.launch(c.effectors[0], to: Transform(translation: c.world([x0 - 0.022, Dim.tableY + 0.033, 0.41])), duration: 0.18)
                await self.animator.move(c.effectors[1], to: Transform(translation: c.world([x1 + 0.022, Dim.tableY + 0.033, 0.41])), duration: 0.18)
                if Task.isCancelled { return }
                SoundEngine.shared.play(.clack, seat: s, volume: 0.12)
                self.relax(s, side: 0)
                self.relax(s, side: 1, delay: 0.06)
            }
        case ..<0.62:                                           // 托腮看别人打
            let side = chance(0.6) ? 0 : 1
            gesture(s) { [weak self] in
                c.setGrip(side, 0.15)
                c.setRaise(side, 1)
                await self?.animator.wait(Double.random(in: 2.0...4.5))
                if Task.isCancelled { return }
                c.setRaise(side, 0)
                c.setGrip(side, 0)
            }
        case ..<0.78:
            c.setPosture(Float.random(in: -0.12 ... -0.05), seconds: Float.random(in: 2.5...5))
        default:                                                // 手换个地方搁
            relax(s, side: Int.random(in: 0...1))
        }
    }
}

func simd_mixTransform(_ a: Transform, _ b: Transform, _ t: Float) -> Transform {
    Transform(scale: a.scale, rotation: simd_slerp(a.rotation, b.rotation, t), translation: simd_mix(a.translation, b.translation, SIMD3(repeating: t)))
}
