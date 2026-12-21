import RealityKit
import UIKit
import MahjongCore

/// 主页“三缺一”：三位牌友坐好了，空着的位子留给你；菜单就是你面前的一手牌。
enum LobbyMenu: String, CaseIterable {
    case online, friends, play, sit, record, rules, settings
    var label: String {
        switch self {
        case .online: return "好友同桌"
        case .friends: return "牌友"
        case .play: return "玩法大厅"
        case .sit: return "入座开局"
        case .record: return "战绩"
        case .rules: return "规则"
        case .settings: return "设置"
        }
    }
}

extension TableScene {
    static let homeFov: Float = 50
    func homeCamera(_ t: Float = 0) -> Transform {
        let top = Dim.tableY
        return Self.look(from: [sin(t * 0.21) * 0.035, top + 0.50 + sin(t * 0.17) * 0.010, 0.98], at: [sin(t * 0.21) * 0.01, top + 0.115, -0.10])
    }

    func startLobby() async {
        showcaseOn = true
        focused = nil
        for s in 0..<4 { settle(s) }
        seats = Array(repeating: SeatModel(), count: 4)
        discardPlacement = [:]; horses = []; horseHits = []; selected = nil; raised = []
        setTurn(nil)
        setHomeMode()
        if characters.count == 4 { characters[0].body.isEnabled = false }
        for c in characters { c.setGrip(0, 0); c.setGrip(1, 0) }
        for s in 1..<max(1, characters.count) { for side in 0..<2 { relax(s, side: side) } }
        setWinds(dealer: 0)
        await buildMenu()
        var all = RuleSet.sichuan.tileSet.makeTiles()
        await prepareTiles(all)
        guard showcaseOn else { return }
        all.shuffle()
        buildWall(tiles: all, dealer: 0, dice: [3, 4])
        for s in 1..<4 {
            let lo = (s - 1) * 13
            let h: [Tile] = Array(all[lo..<(lo + 13)])
            seats[s].hand = h.sortedForHand()
        }
        for t in all.dropFirst(39) { if let e = entities[t.id], let tr = wallTransforms[t.id] { e.transform = tr } }
        for s in 1..<4 { for (id, tr) in targets(for: s) { entities[id]?.transform = tr } }
        // 自己面前那道墙让给菜单
        for t in all {
            guard let e = entities[t.id] else { continue }
            let p = e.position
            if p.z > 0.28, abs(p.x) < 0.28 { e.isEnabled = false }
        }
        animator.launch(camera, to: homeCamera(Float(animator.time)), duration: 1.2)
        let from = animator.time
        var nextGlance = animator.time + 2.5
        lobbyTicket += 1
        let ticket = lobbyTicket
        animator.every { [weak self] now in
            guard let self, self.showcaseOn, ticket == self.lobbyTicket else { return false }
            if let d = Self.debugCamera { self.camera.transform = d.0; self.camera.camera.fieldOfViewInDegrees = d.1; return true }
            if self.focused == nil, now - max(from, self.focusEnded) > 1.25 { self.camera.transform = self.homeCamera(Float(now)) }
            if let e = self.menuTiles[.sit], self.focused == nil, !self.menuBusy {      // “入座”轻轻浮动，招呼你坐下
                let bob: Float = 0.004 + 0.004 * sin(Float(now) * 2.2)
                e.position.y = self.menuRest[.sit]!.translation.y + bob
            }
            if now > nextGlance, self.focused == nil {                                   // 牌友时不时抬头看你一眼：来不来？
                nextGlance = now + Double.random(in: 2.5...6)
                self.characters.dropFirst().randomElement()?.setInterest(self.camera.position)
            }
            return true
        }
    }

    /// 入座：菜单收进桌里，镜头坐下。
    func leaveLobby() {
        showcaseOn = false
        unfocus()
        for (k, e) in menuTiles {
            var t = menuRest[k]!
            t.translation.y -= 0.16
            animator.launch(e, to: t, duration: 0.45, ease: .easeInOut)
        }
        for e in titleTiles {
            var t = e.transform
            t.translation.y -= 0.18
            animator.launch(e, to: t, duration: 0.5, ease: .easeInOut)
        }
        for c in characters { c.setInterest(nil); c.lookTarget = nil }
        Task { [weak self] in
            await self?.animator.wait(1.0)      // 等镜头坐定再显示自己的身体，不然途中会穿过自己的头
            guard let self, !self.showcaseOn else { return }
            self.lobbyRoot.isEnabled = false
            if self.characters.count == 4 { self.characters[0].body.isEnabled = true }
        }
    }

    private func buildMenu() async {
        if lobbyRoot.parent == nil {
            root.addChild(lobbyRoot)
            let order = LobbyMenu.allCases
            let scale: Float = 2.45, gap: Float = 0.0065, w = Dim.tileW * scale
            let total = Float(order.count) * w + Float(order.count - 1) * gap + w * 0.26
            var x = -total / 2
            for k in order {
                let s = k == .sit ? scale * 1.26 : scale, ww = Dim.tileW * s
                guard let e = await factory.makeSign("t_menu_\(k.rawValue)") else { continue }
                e.name = "menu-\(k.rawValue)"
                var ac = AccessibilityComponent(); ac.isAccessibilityElement = true; ac.label = LocalizedStringResource(stringLiteral: k.label); ac.traits = .button
                e.components.set(ac)
                let lean = simd_quatf(angle: -0.42, axis: [1, 0, 0])
                menuRest[k] = Transform(scale: SIMD3(repeating: s), rotation: lean, translation: [x + ww / 2, Dim.tableY + Dim.tileH * s * 0.5 * cos(0.42) + 0.008, 0.372])
                menuTiles[k] = e
                receiveLight(e)
                lobbyRoot.addChild(e)
                x += ww + gap
            }
            let names = ["kong", "ke", "ma", "jiang"], ts: Float = 3.6
            for (i, n) in names.enumerated() {
                guard let e = await factory.makeSign("t_title_\(n)") else { continue }
                let yaw = Float([0.10, -0.03, 0.05, -0.09][i])
                e.transform = titleRest(i, ts, yaw)
                titleTiles.append(e)
                receiveLight(e)
                lobbyRoot.addChild(e)
            }
        }
        lobbyRoot.isEnabled = true
        for (k, e) in menuTiles { var low = menuRest[k]!; low.translation.y -= 0.16; e.transform = low }
        for e in titleTiles { e.position.y = -1 }
    }

    /// 菜单牌一张张从桌面升起来，标题四张牌依次拍在桌上。
    func raiseMenu() {
        for (i, k) in LobbyMenu.allCases.enumerated() {
            guard let e = menuTiles[k], let r = menuRest[k] else { continue }
            var low = r
            low.translation.y -= 0.16
            e.transform = low
            animator.launch(e, to: r, duration: 0.55, ease: .easeOut, delay: 0.1 + Double(i) * 0.06)
        }
        for (i, e) in titleTiles.enumerated() {
            let r = titleRest(i, 3.6, Float([0.10, -0.03, 0.05, -0.09][i]))
            var high = r
            high.translation.y += 0.5
            e.transform = high
            animator.launch(e, to: r, duration: 0.38, ease: .hit, delay: 0.25 + Double(i) * 0.13) { SoundEngine.shared.play(.clack, volume: 0.9) }
        }
    }

    private func titleRest(_ i: Int, _ s: Float, _ yaw: Float) -> Transform {
        Transform(scale: SIMD3(repeating: s), rotation: simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: -0.10, axis: [1, 0, 0]),
                  translation: [(Float(i) - 1.5) * Dim.tileW * s * 1.10, Dim.tableY + Dim.tileH * s * 0.5 + 0.002, 0.10 + [0, 0.012, 0.004, 0.014][i]])
    }

    /// 点菜单牌：像出牌一样抽起来，再放回去。
    func tapMenu(_ name: String) async -> LobbyMenu? {
        guard showcaseOn, !menuBusy, focused == nil, name.hasPrefix("menu-"), let k = LobbyMenu(rawValue: String(name.dropFirst(5))),
              let e = menuTiles[k], let r = menuRest[k] else { return nil }
        menuBusy = true
        defer { menuBusy = false }
        SoundEngine.shared.play(.tileSlide, volume: 0.7)
        var up = r
        up.translation += [0, 0.030, 0.010]
        await animator.move(e, to: up, duration: 0.12, ease: .easeOut)
        animator.launch(e, to: r, duration: 0.16, ease: .hit) { SoundEngine.shared.play(.clack, volume: 0.8) }
        return k
    }

    /// 认识牌友：镜头凑到他面前。
    func focus(_ seat: Int) {
        guard characters.count == 4, seat > 0 else { return }
        if let f = focused, f != seat { characters[f].lookTarget = nil }
        focused = seat
        let q = Self.seatRotation(seat)
        let eye = q.act([0.10, 1.30, -0.12]), at = q.act([-0.20, 1.10, 0.66])
        animator.launch(camera, to: Self.look(from: eye, at: at), duration: 1.1, ease: .easeInOut)
        fovGoal = 40
        characters[seat].lookTarget = eye
        characters[seat].setMood(0.7, seconds: 3)
        lobbyRoot.isEnabled = false
    }
    func unfocus() {
        guard let f = focused else { return }
        characters[f].lookTarget = nil
        focused = nil
        focusEnded = animator.time
        lobbyRoot.isEnabled = true
        guard showcaseOn else { return }
        fovGoal = Self.homeFov
        animator.launch(camera, to: homeCamera(Float(animator.time + 1.2)), duration: 1.2, ease: .easeInOut)
    }
}
