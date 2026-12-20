import RealityKit
import Foundation
import MahjongCore

/// 打牌的手上功夫：每个动作都拆成真人的步骤，速度按距离算、每次略有不同，
/// 三种出牌手法、摸牌先端详、打完再插牌、等牌时有小动作。
extension TableScene {

    // MARK: 基本功

    /// 第一人称时动作要利落，手也不能老挡着牌。
    func isFirstPerson(_ seat: Int) -> Bool { seat == humanSeat && cameraMode.isFirstPerson }
    private func person(_ seat: Int) -> (any TablePerson)? { seat < characters.count ? characters[seat] : nil }
    private func chance(_ p: Float) -> Bool { Float.random(in: 0...1) < p }
    private func pos(_ id: Int) -> SIMD3<Float>? { entities[id]?.position }

    /// 手移动要多久：越远越久（人手的规律），再加上各人快慢和一点随机。
    func pace(_ seat: Int, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> TimeInterval {
        let t = (0.15 + 0.50 * Double(simd_length(a - b))) * (person(seat)?.habit.tempo ?? 1) * Double.random(in: 0.88...1.16)
        return max(0.11, min(0.62, isFirstPerson(seat) ? t * 0.72 : t))
    }

    /// 手掌按在一张牌上时的位置（掌心比牌面高一点）。
    func grip(_ p: SIMD3<Float>) -> Transform { Transform(translation: p + [0, 0.028, 0]) }

    /// 手不走直线：往外侧绕一点。
    private func bow(_ seat: Int, _ side: Int, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        Self.seatRotation(seat).act([(side == 0 ? -1 : 1) * Float.random(in: 0.04...0.11) * simd_length(a - b), 0, 0])
    }

    /// 伸手：边伸边张开手指，到了才捏。
    func reach(_ seat: Int, side: Int = 1, to p: SIMD3<Float>, arc: Float = 0.03, hurry: Double = 1) async {
        guard let c = person(seat) else { return }
        let h = c.effectors[side], g = grip(p), from = h.position, t = pace(seat, from, g.translation) * hurry
        c.lookTarget = p                                   // 眼睛先到，手后到
        c.setRaise(side, 0)
        c.setGrip(side, 0.35)
        await animator.move(h, to: g, duration: t, arc: arc + 0.05 * simd_length(from - g.translation), bow: bow(seat, side, from, p), ease: .reach)
        c.setGrip(side, 1)
        if !isFirstPerson(seat) { await animator.wait(Double.random(in: 0.03...0.08)) }
    }

    /// 手和牌一起移动（手拿着牌）。
    func carry(_ seat: Int, side: Int = 1, tile e: Entity, to tr: Transform, duration: TimeInterval? = nil,
               arc: Float, look: Bool = true, ease: Animator.Ease = .reach) async {
        let t = duration ?? pace(seat, e.position, tr.translation)
        let b = bow(seat, side, e.position, tr.translation) * 0.5
        if let c = person(seat) {
            if look { c.lookTarget = tr.translation }
            animator.launch(c.effectors[side], to: grip(tr.translation), duration: t, arc: arc, bow: b, ease: ease)
        }
        await animator.move(e, to: tr, duration: t, arc: arc, bow: b, ease: ease)
    }

    /// 几张牌一起拿（起牌、碰、杠）。
    private func carry(_ seat: Int, side: Int = 1, tiles: [(Entity, Transform)], arc: Float, duration: TimeInterval? = nil) async {
        guard !tiles.isEmpty else { return }
        let n = Float(tiles.count)
        let a = tiles.reduce(SIMD3<Float>()) { $0 + $1.0.position } / n, b = tiles.reduce(SIMD3<Float>()) { $0 + $1.1.translation } / n
        let t = duration ?? pace(seat, a, b), w = bow(seat, side, a, b) * 0.5
        if let c = person(seat) {
            c.lookTarget = b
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
        c.setGrip(side, 0)
        c.setRoll(side, isFirstPerson(seat) ? 0 : Float.random(in: 0.05...0.45))
        c.setRaise(side, 0)
        let h = c.effectors[side], to = c.restPoint(side)
        animator.launch(h, to: Transform(translation: to), duration: pace(seat, h.position, to) * 1.35, arc: 0.012,
                        bow: bow(seat, side, h.position, to), ease: .reach, delay: delay)
    }

    func talk(_ seat: Int, seconds: Float) { person(seat)?.talk(seconds) }

    /// 胡了的人笑着往后一靠，其余人凑过去看牌、撇嘴。
    func smile(_ winner: Int) {
        for (s, c) in characters.enumerated() {
            c.setMood(s == winner ? 1 : -0.5, seconds: s == winner ? 6 : 3)
            c.setPosture(s == winner ? 0.04 : Float.random(in: 0.04...0.12), seconds: 3)
        }
    }

    /// 让别人留意某个地方。
    private func attract(_ p: SIMD3<Float>?, except seat: Int) {
        for (s, c) in characters.enumerated() where s != seat { c.setInterest(p) }
    }

    /// 正式动作开始前，收掉正在做的小动作，动过的牌放回原位。
    func settle(_ seat: Int) {
        lastAction[seat] = animator.time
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
        let from = group.reduce(SIMD3<Float>()) { $0 + $1.0.position } / Float(group.count)
        await reach(seat, to: from, hurry: 0.74)
        SoundEngine.shared.play(.tileSlide, seat: seat)
        person(seat)?.setRoll(1, 0.5)
        await carry(seat, tiles: group, arc: 0.045, duration: pace(seat, from, group[0].1.translation) * 0.78)
        SoundEngine.shared.play(.clack, seat: seat, volume: 0.35)
        relax(seat)
    }

    /// 理牌：本家直接排好；别家真的一张张抽出来插到位。
    func sortHand(seat: Int) {
        settle(seat)
        let before = seats[seat].hand + (seats[seat].drawn.map { [$0] } ?? [])
        seats[seat].drawn = nil
        let after = before.sortedForHand(wildcard: wildKind)
        seats[seat].hand = after
        guard let c = person(seat), !isFirstPerson(seat), before.map(\.id) != after.map(\.id) else {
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
            for _ in 0..<5 {
                guard let i = order.indices.max(by: { abs(want[order[$0]]! - $0) < abs(want[order[$1]]! - $1) }),
                      case let j = want[order[i]]!, i != j, let e = self.entities[order[i]] else { break }
                let side = i < order.count / 2 ? 0 : 1
                await self.reach(seat, side: side, to: e.position, arc: 0.005, hurry: 0.7)
                if Task.isCancelled { return }
                let id = order.remove(at: i)
                order.insert(id, at: j)
                var lift = e.transform
                lift.translation += up
                await self.carry(seat, side: side, tile: e, to: lift, duration: 0.10, arc: 0, look: false)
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

    // MARK: 摸牌、想牌、出牌

    func animateDraw(seat: Int, tile: Tile) async {
        settle(seat)
        seats[seat].drawn = tile
        guard let e = entities[tile.id], let tr = targets(for: seat)[tile.id] else { return }
        attract(e.position, except: seat)
        await reach(seat, to: e.position)
        SoundEngine.shared.play(.tileSlide, seat: seat)
        guard let c = person(seat), !isFirstPerson(seat) else {
            await carry(seat, tile: e, to: tr, arc: 0.04)
            relax(seat)
            return
        }
        c.setRoll(1, 0.55)
        if chance(0.62) {       // 拿到眼前，拇指搓一下牌面，看清了再放
            let hold = world(seat, [Float.random(in: 0.06...0.15), Float.random(in: 0.062...0.09), Float.random(in: 0.35...0.385)],
                             simd_quatf(angle: Float.random(in: 0.25...0.6), axis: [1, 0, 0]) * simd_quatf(angle: Float.random(in: -0.15...0.15), axis: [0, 0, 1]))
            await carry(seat, tile: e, to: hold, arc: 0.03)
            c.setGrip(1, 0.8)
            await animator.wait(Double.random(in: 0.08...0.30) * c.habit.tempo)
            c.setGrip(1, 1)
            await carry(seat, tile: e, to: tr, arc: 0.006)
        } else {
            await carry(seat, tile: e, to: tr, arc: 0.04)
        }
        SoundEngine.shared.play(.clack, seat: seat, volume: 0.25)
        // 手不急着收，还搭在牌上
        c.setGrip(1, 0.5)
        c.setRoll(1, 0.25)
        c.lookTarget = world(seat, [Float.random(in: -0.2...0.05), 0.03, 0.39], Self.upright).translation
        animator.launch(c.effectors[1], to: Transform(translation: tr.translation + Self.seatRotation(seat).act([0.012, 0.030, 0.022])), duration: 0.22)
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
        let final = placeDiscard(seat: seat, index: m.discards.count)
        discardPlacement[tile.id] = final
        m.discards.append(tile)
        seats[seat] = m
        if selected == tile.id { selected = nil }
        guard let e = entities[tile.id] else { return }
        let first = isFirstPerson(seat), c = person(seat), habit = c?.habit ?? Habit()
        let q = Self.seatRotation(seat)

        await reach(seat, to: e.position, arc: 0.008, hurry: first ? 0.75 : 0.9)
        c?.setRoll(1, 0.2)
        var lift = e.transform
        lift.translation += q.act([0, Float.random(in: 0.026...0.04), Float.random(in: -0.012...0.002)])
        lift.rotation = q * simd_quatf(angle: -0.35, axis: [1, 0, 0])
        await carry(seat, tile: e, to: lift, duration: 0.11, arc: 0, look: false, ease: .easeOut)

        let style = Float.random(in: 0...1)
        if style < habit.slap {
            // 拍：举高一点，眼睛盯着河里，“啪”地按下去
            var above = final
            above.translation += q.act([Float.random(in: -0.01...0.01), Float.random(in: 0.055...0.085), 0.018])
            above.rotation = q * simd_quatf(angle: Float.random(in: -0.1...0.1), axis: [0, 1, 0]) * simd_quatf(angle: -1.15, axis: [1, 0, 0])
            await carry(seat, tile: e, to: above, arc: 0.025)
            await carry(seat, tile: e, to: final, duration: 0.085, arc: 0, ease: .hit)
            SoundEngine.shared.play(.clack, seat: seat, volume: 1.15)
            attract(final.translation, except: seat)
            c?.setGrip(1, 0.15)
            if !first { await animator.wait(Double.random(in: 0.05...0.14)) }
        } else if style < habit.slap + habit.flick {
            // 甩：手没到底就松开，牌自己滑出去，转一点角度停住
            var go = final
            go.translation += q.act([Float.random(in: -0.008...0.008), 0, Float.random(in: 0.045...0.07)])
            go.rotation = q * simd_quatf(angle: Float.random(in: -0.3...0.3), axis: [0, 1, 0]) * q.inverse * final.rotation
            await carry(seat, tile: e, to: go, arc: 0.03)
            SoundEngine.shared.play(.clack, seat: seat, volume: 0.75)
            SoundEngine.shared.play(.tileSlide, seat: seat, volume: 0.5)
            attract(final.translation, except: seat)
            c?.setGrip(1, 0)
            if let h = c?.effectors[1] {        // 手顺势往前带一点，抬起来
                animator.launch(h, to: Transform(translation: h.position + q.act([0.006, 0.022, -0.022])), duration: 0.16, ease: .easeOut)
            }
            await animator.move(e, to: final, duration: 0.24, ease: .easeOut)
        } else {
            // 放：稳稳搁下，用指尖推正
            var near = final
            near.translation += q.act([Float.random(in: -0.005...0.005), 0, Float.random(in: 0.010...0.022)])
            near.rotation = simd_quatf(angle: Float.random(in: -0.14...0.14), axis: [0, 1, 0]) * final.rotation
            await carry(seat, tile: e, to: near, arc: 0.042)
            SoundEngine.shared.play(.clack, seat: seat, volume: 0.85)
            attract(final.translation, except: seat)
            c?.setGrip(1, 0.7)
            await carry(seat, tile: e, to: final, duration: 0.14, arc: 0, ease: .easeOut)
        }

        // 收尾不占用牌局时间：别人已经可以伸手摸牌了
        guard let d = insert, !first, c != nil else {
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
        if let i = seats[seat].melds.firstIndex(where: { $0.baseKind == meld.baseKind }) {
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

    /// 胡牌：先把胡的那张亮出来，再双手把手牌“推倒”。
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
        smile(s)
        if let e = entities[record.tile.id], let tr = targets(for: s)[record.tile.id] {
            await reach(s, to: e.position, arc: 0.03, hurry: 0.85)
            var up = tr
            up.translation.y += 0.07
            await carry(s, tile: e, to: up, arc: 0.03)
            await carry(s, tile: e, to: tr, duration: 0.09, arc: 0, ease: .hit)
            SoundEngine.shared.play(.clack, seat: s, volume: 1.2)
        }
        attract(world(s, [0, 0, 0.38], Self.upright).translation, except: s)
        // 两只手扶住整排牌，往前一推，“啪”地亮出来
        if let c = person(s) {
            for side in 0..<2 { c.setGrip(side, 0.25) }
            c.lookTarget = world(s, [-0.05, 0, 0.39], Self.upright).translation
            animator.launch(c.effectors[0], to: Transform(translation: c.world([-0.22, Dim.tableY + 0.045, 0.425])), duration: 0.32, arc: 0.03, ease: .reach)
            await animator.move(c.effectors[1], to: Transform(translation: c.world([0.08, Dim.tableY + 0.045, 0.425])), duration: 0.34, arc: 0.03, ease: .reach)
            animator.launch(c.effectors[0], to: Transform(translation: c.world([-0.22, Dim.tableY + 0.02, 0.36])), duration: 0.24, ease: .easeOut)
            animator.launch(c.effectors[1], to: Transform(translation: c.world([0.08, Dim.tableY + 0.02, 0.36])), duration: 0.24, ease: .easeOut)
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
        for (k, t) in list.enumerated() {
            guard let e = entities[t.id] else { continue }
            let x = (Float(k) - Float(list.count - 1) / 2) * (Dim.tileW + 0.005)
            let down = world(seat, [x, Dim.tileD / 2 + 0.0003, 0.245], Self.faceDown)
            attract(down.translation, except: seat)
            await reach(seat, to: e.position, hurry: 0.85)
            SoundEngine.shared.play(.tileSlide, seat: seat)
            await carry(seat, tile: e, to: down, arc: 0.05)
            horses.append(t)
            let hit = hitIDs.contains(t.id)
            let up = world(seat, [x, Dim.tileD / 2 + 0.0003, hit ? 0.225 : 0.245], Self.faceUp)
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
            let n = Float(seats[s].hand.count)
            let x0 = -0.31 as Float, x1 = x0 + n * Dim.tileW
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
