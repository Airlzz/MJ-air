import SwiftUI
import MahjongCore

struct Callout: Identifiable, Equatable {
    let id = UUID()
    let seat: Int
    let text: String
    let big: Bool
}

struct ScoreFloat: Identifiable, Equatable {
    let id = UUID()
    let seat: Int
    let delta: Int
}

/// 抓马时屏幕中间的小面板：抓一张亮一张，中的描金边。
struct HorseShow {
    let seat: Int
    let total: Int
    let hits: Set<Int>
    var tiles: [Tile] = []
    var summary: String?
}

enum HumanPhase {
    case waiting
    case exchange
    case missingSuit(suggested: Suit)
    case turn(TurnOptions)
    case claim(tile: Tile, options: [ClaimOption])
    case handOver(HandResult)
    /// 手搓桌，你坐庄：等你把骰子抛出去。
    case dice
}

/// 牌局里要一直记着的牌：宝牌、金、赖子、宝。
struct KeyTile: Identifiable, Equatable { let label: String; let kind: TileKind; let id = UUID() }

/// 一桌的总导演：规则引擎出结果 → 场景演动画、放声音 → 轮到谁就问谁（真人点屏幕 / AI 思考）。
/// 以后联网：把 AI 座位换成“远端玩家”，引擎搬到服务器，这里只消费事件即可。
@MainActor
@Observable
final class GameController {
    let rules: RuleSet
    let scene: TableScene
    private(set) var game: MahjongGame

    let humanSeat = 0
    var names: [String]
    private var ais: [MahjongAI]
    private var humanStandIn = MahjongAI(personality: AIPersonality.presets[0])
    private var rng: SeededRandom

    // 界面状态
    var loading = true
    var phase: HumanPhase = .waiting
    var callouts: [Callout] = []
    var floats: [ScoreFloat] = []
    var scores: [Int]
    var dealer = 0
    var turnSeat: Int?
    var wallRemaining = 0
    var missingSuits: [Suit?] = [nil, nil, nil, nil]
    var wonSeats: Set<Int> = []
    var exchangeSelection: Set<Int> = []
    var autoPlay = false
    var handNumber = 0
    var roundWind: TileKind = .east
    var hint: String?
    var horseShow: HorseShow?
    var diceText: String?
    var selectedTileID: Int?
    var keyTiles: [KeyTile] = []
    var readySeats: Set<Int> = []
    /// 按下“立直 / 听 / 敲”以后，等你选打哪张。
    var choosingReady = false
    @ObservationIgnored private var diceContinuation: CheckedContinuation<SIMD2<Float>?, Never>?
    @ObservationIgnored private var waitsCache: (key: [Int], waits: [TileKind]) = ([], [])

    private var humanContinuation: CheckedContinuation<PlayerDecision, Never>?
    private var nextHandContinuation: CheckedContinuation<Void, Never>?
    private var loopTask: Task<Void, Never>?

    init(rules: RuleSet, scene: TableScene) {
        self.rules = rules
        self.scene = scene
        let seed = UInt64.random(in: .min ... .max)      // 系统级真随机，不用时间当种子
        self.rng = SeededRandom(seed: .random(in: .min ... .max))
        let seatNames = [Pref.nickname, "王叔", "李姐", "阿强"]
        self.names = seatNames
        self.game = MahjongGame(rules: rules, seed: seed, names: seatNames, dealer: 0)
        self.scores = Array(repeating: rules.startingScore, count: 4)
        self.ais = [
            MahjongAI(personality: AIPersonality.presets[0]),
            MahjongAI(personality: AIPersonality.presets[0]),
            MahjongAI(personality: AIPersonality.presets[2]),
            MahjongAI(personality: AIPersonality.presets[1]),
        ]
        applyPreferences()
    }

    var useCantonese: Bool { SoundEngine.shared.voiceLanguage == "zh-HK" }

    // MARK: - 启动

    func start() {
        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            guard let self else { return }
            SoundEngine.shared.start()
            await self.scene.buildRoom()
            self.scene.setTable(hand: Pref.handWash)
            await self.scene.prepareTiles(self.rules.tileSet.makeTiles())
            if let v = UserDefaults.standard.object(forKey: "cameraMode") as? Int, let m = CameraMode(rawValue: v) { self.scene.applyCamera(m) } else { self.scene.applyCamera(.lookUp) }
            self.loading = false
            let env = ProcessInfo.processInfo.environment
            if env["MJ_PLAY"] != nil {
                self.autoPlay = true
                if let m = env["MJ_MODE"].flatMap(Int.init).flatMap(CameraMode.init) { self.scene.applyCamera(m) }
                if let v = env["MJ_SPEED"].flatMap(Double.init) { self.scene.animator.speed = v }
                self.scene.logFrames = true
            }
            await self.mainLoop()
        }
    }

    /// 设置页改完立刻生效。
    func applyPreferences() {
        let cantonese = rules.scoring == .cantonese || rules.scoring == .guangdongTuidao
        let auto = cantonese ? "zh-HK" : rules.scoring == .taiwan ? "zh-TW" : "zh-CN"
        let pick = Pref.d.string(forKey: "dialect") ?? "auto"
        SoundEngine.shared.voiceLanguage = pick == "auto" ? auto : pick
        SoundEngine.shared.applySettings()
        scene.animator.speed = Pref.speed
        names[humanSeat] = Pref.nickname
    }

    /// 离桌：把没做完的动作快进掉，等牌局循环真正停下。
    func shutdown() async {
        stop()
        scene.animator.speed = 30
        await loopTask?.value
        scene.animator.speed = 1
    }

    func stop() {
        loopTask?.cancel()
        humanContinuation?.resume(returning: .pass)
        humanContinuation = nil
        nextHandContinuation?.resume()
        nextHandContinuation = nil
        flickDice(nil)
    }

    private func mainLoop() async {
        var events = game.startHand()
        while !Task.isCancelled {
            await play(events)
            if ProcessInfo.processInfo.environment["MJ_PLAY"] != nil, !Task.isCancelled, case .turn = game.pending {      // 调试：桌上的牌必须和引擎里的一致
                for s in 0..<4 where !game.players[s].hasWon {
                    let a = Set(game.players[s].hand.map(\.id)), m = scene.seats[s], b = Set((m.hand + (m.drawn.map { [$0] } ?? [])).map(\.id))
                    if a != b { debugLog("MJ MISMATCH seat \(s) 少 \(a.subtracting(b)) 多 \(b.subtracting(a))") }
                }
            }
            if case .handOver = game.pending {
                if ProcessInfo.processInfo.environment["MJ_PLAY"] != nil {       // 调试：自动连打，打印每局结果
                    debugLog("MJ hand \(handNumber) scores \(scores) sum \(scores.reduce(0, +)) wall \(wallRemaining)")
                    Task { [weak self] in try? await Task.sleep(for: .seconds(2)); self?.nextHand() }
                }
                if Task.isCancelled { return }
                await withCheckedContinuation { self.nextHandContinuation = $0 }
                if Task.isCancelled { return }
                phase = .waiting
                wonSeats = []
                missingSuits = [nil, nil, nil, nil]
                readySeats = []
                keyTiles = []
                game.reseed(.random(in: .min ... .max))
                events = game.startNextHand()
                continue
            }
            events = await step()
        }
    }

    // MARK: - 轮到谁

    private func step() async -> [GameEvent] {
        switch game.pending {
        case .exchange(let waiting):
            var events: [GameEvent] = []
            for s in waiting.sorted() where s != humanSeat {
                let v = game.view(for: s)
                let pick = ais[s].chooseExchange(view: v)
                events += (try? game.submit(.exchange(pick), seat: s)) ?? []
            }
            if waiting.contains(humanSeat) {
                if autoPlay {
                    let pick = humanStandIn.chooseExchange(view: game.view(for: humanSeat))
                    events += (try? game.submit(.exchange(pick), seat: humanSeat)) ?? []
                } else {
                    hint = "换三张：选三张同花色的牌"
                    exchangeSelection = []
                    phase = .exchange
                    events += await askHuman()
                    exchangeSelection = []
                    scene.setRaised([])
                }
            }
            hint = nil
            return events

        case .missingSuit(let waiting):
            var events: [GameEvent] = []
            for s in waiting.sorted() where s != humanSeat {
                let suit = ais[s].chooseMissingSuit(view: game.view(for: s))
                events += (try? game.submit(.missingSuit(suit), seat: s)) ?? []
            }
            if waiting.contains(humanSeat) {
                let suggested = humanStandIn.chooseMissingSuit(view: game.view(for: humanSeat))
                if autoPlay {
                    events += (try? game.submit(.missingSuit(suggested), seat: humanSeat)) ?? []
                } else {
                    hint = "定缺：选一门不要的花色"
                    phase = .missingSuit(suggested: suggested)
                    events += await askHuman()
                }
            }
            hint = nil
            return events

        case .turn(let opts):
            turnSeat = opts.seat
            scene.setTurn(opts.seat)
            if opts.seat == humanSeat, !opts.readyDiscards.isEmpty, ProcessInfo.processInfo.environment["MJ_STOPREADY"] != nil {      // 调试：托管到能报听就交还给人
                autoPlay = false
                scene.animator.speed = 1
            }
            if opts.seat == humanSeat, game.players[humanSeat].ready, !opts.canSelfWin, opts.kongKinds.isEmpty, let d = opts.drawnTile {   // 报了听，摸什么打什么
                await scene.think(seat: humanSeat, seconds: 0.6)
                return (try? game.submit(.discard(d), seat: humanSeat)) ?? fallbackDiscard(opts)
            }
            if opts.seat == humanSeat && !autoPlay {
                phase = .turn(opts)
                if Pref.d.bool(forKey: "haptics") { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                if let miss = game.players[humanSeat].missingSuit,
                   game.players[humanSeat].hand.contains(where: { $0.kind.suit == miss }) {
                    hint = "先打完缺的那门（\(miss.name)）"
                } else {
                    hint = opts.afterClaim ? "请出牌" : nil
                }
                return await askHuman()
            }
            let seat = opts.seat
            let ai = seat == humanSeat ? humanStandIn : ais[seat]
            let view = game.view(for: seat)
            let seed = rng.next()
            let think = await Task.detached { () -> Double in
                var r = SeededRandom(seed: seed)
                return ai.thinkingSeconds(view: view, options: opts, random: &r)
            }.value
            // 有时想都不想就打，有时犹豫半天
            let mood = [0.45, 0.8, 1, 1, 1.25, 1.7].randomElement()!
            await scene.think(seat: seat, seconds: think * mood)
            let decision = await Task.detached { ai.chooseTurn(view: view, options: opts) }.value
            return (try? game.submit(decision, seat: seat)) ?? fallbackDiscard(opts)

        case .claim(let w):
            var events: [GameEvent] = []
            // 别人的反应有一点点延迟，像真人在看牌
            let aiSeats = w.waiting.sorted().filter { $0 != humanSeat || autoPlay }
            if !aiSeats.isEmpty { try? await Task.sleep(for: .seconds(Double.random(in: 0.35...0.8))) }
            for s in aiSeats {
                let ai = s == humanSeat ? humanStandIn : ais[s]
                let view = game.view(for: s)
                let opts = w.options[s] ?? []
                let d = await Task.detached { ai.chooseClaim(view: view, tile: w.tile, options: opts) }.value
                events += (try? game.submit(d, seat: s)) ?? []
            }
            if w.waiting.contains(humanSeat) && !autoPlay {
                phase = .claim(tile: w.tile, options: w.options[humanSeat] ?? [])
                events += await askHuman()
            }
            return events

        case .handOver, .idle:
            return []
        }
    }

    private func fallbackDiscard(_ opts: TurnOptions) -> [GameEvent] {
        guard let id = opts.discardable.first, let t = game.players[opts.seat].hand.first(where: { $0.id == id }) else { return [] }
        return (try? game.submit(.discard(t), seat: opts.seat)) ?? []
    }

    /// 等真人操作；不合法就提示并重新等。
    private func askHuman() async -> [GameEvent] {
        while !Task.isCancelled {
            let d = await withCheckedContinuation { self.humanContinuation = $0 }
            if Task.isCancelled { return [] }
            do {
                let events = try game.submit(d, seat: humanSeat)
                phase = .waiting
                hint = nil
                selectedTileID = nil
                choosingReady = false
                scene.setRaised([])
                return events
            } catch {
                hint = "\(error)"
                SoundEngine.shared.play(.button)
            }
        }
        return []
    }

    // MARK: - 真人输入

    func decide(_ d: PlayerDecision) {
        guard let c = humanContinuation else { return }
        humanContinuation = nil
        SoundEngine.shared.play(.button)
        c.resume(returning: d)
    }

    func tapTile(_ id: Int) {
        guard scene.isInHumanHand(id), let tile = scene.tiles[id] else { return }
        switch phase {
        case .turn(let opts):
            if choosingReady {
                guard opts.readyDiscards.contains(id) else { hint = "打这张听不了，选抽高的牌"; return }
                scene.select(nil)
                decide(.ready(tile))
                return
            }
            guard opts.discardable.contains(id) else {
                hint = "这张现在不能打"
                return
            }
            if selectedTileID == id || Pref.d.bool(forKey: "oneTap") {
                scene.select(nil)
                decide(.discard(tile))
            } else {
                selectedTileID = id
                scene.select(id)
                SoundEngine.shared.play(.button, volume: 0.4)
            }
        case .exchange:
            if exchangeSelection.contains(id) {
                exchangeSelection.remove(id)
            } else {
                let suit = tile.kind.suit
                let current = exchangeSelection.compactMap { scene.tiles[$0]?.kind.suit }
                if !current.isEmpty && current.first != suit { exchangeSelection = [] }
                if exchangeSelection.count < 3 { exchangeSelection.insert(id) }
            }
            scene.setRaised(exchangeSelection)
            SoundEngine.shared.play(.button, volume: 0.4)
        default:
            break
        }
    }

    var readyWord: String { rules.scoring == .riichi ? "立直" : rules.scoring == .shanghai ? "敲" : "听" }

    func toggleReady(_ opts: TurnOptions) {
        choosingReady.toggle()
        selectedTileID = nil
        scene.selected = nil
        scene.setRaised(choosingReady ? opts.readyDiscards : [])
        hint = choosingReady ? "\(readyWord)：选一张抽高的牌打出去" : nil
    }

    /// 往前一滑把骰子抛出去；力度越大抛得越远。
    func flickDice(_ v: SIMD2<Float>?) {
        diceContinuation?.resume(returning: v)
        diceContinuation = nil
    }

    func confirmExchange() {
        let tiles = exchangeSelection.compactMap { scene.tiles[$0] }
        guard tiles.count == 3 else { hint = "要选三张同花色的牌"; return }
        decide(.exchange(tiles))
    }

    func nextHand() {
        nextHandContinuation?.resume()
        nextHandContinuation = nil
    }

    func setAutoPlay(_ on: Bool) {
        autoPlay = on
        if on, humanContinuation != nil {
            switch phase {
            case .turn(let opts):
                let d = humanStandIn.chooseTurn(view: game.view(for: humanSeat), options: opts)
                decide(d)
            case .claim(let tile, let options):
                decide(humanStandIn.chooseClaim(view: game.view(for: humanSeat), tile: tile, options: options))
            case .missingSuit(let s):
                decide(.missingSuit(s))
            case .exchange:
                decide(.exchange(humanStandIn.chooseExchange(view: game.view(for: humanSeat))))
            default: break
            }
        }
    }

    func cycleCamera() {
        let all = CameraMode.allCases
        let next = all[(scene.cameraMode.rawValue + 1) % all.count]
        scene.applyCamera(next)
    }

    func setCamera(_ m: CameraMode) {
        scene.applyCamera(m)
        if m != .free { UserDefaults.standard.set(m.rawValue, forKey: "cameraMode") }      // 下次进来还用这个视角
    }

    /// 我当前听什么（界面提示用）。
    var humanWaits: [TileKind] {
        let p = game.players[humanSeat]
        guard (p.hand.count) % 3 == 1, !p.hasWon else { return [] }
        let key = p.hand.map(\.id) + [p.melds.count, game.wildKind?.index ?? -1]
        if waitsCache.key == key { return waitsCache.waits }
        if ![.sichuan, .hongzhong, .guangdongTuidao, .cantonese, .guobiao, .taiwan].contains(rules.scoring) {
            let w = game.liveWaits(seat: humanSeat, hand: p.hand)
            waitsCache = (key, w)
            return w
        }
        let wild = game.wildKind
        let naturals = p.hand.map(\.kind).filter { $0 != wild }
        let jokers = wild.map { w in p.hand.filter { $0.kind == w }.count } ?? 0
        if let m = p.missingSuit, naturals.contains(where: { $0.suit == m }) { return [] }
        let w = HandAnalyzer.waits(TileCounts(naturals), jokers: jokers, meldCount: p.melds.count, rules: rules,
                                   candidates: rules.tileSet.kinds, excludeSuit: p.missingSuit)
        waitsCache = (key, w)
        return w
    }

    // MARK: - 播放事件

    private func callout(_ seat: Int, _ text: String, big: Bool = true) {
        let c = Callout(seat: seat, text: text, big: big)
        callouts.append(c)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.4))
            self?.callouts.removeAll { $0.id == c.id }
        }
    }

    private func say(_ mandarin: String, _ cantonese: String, seat: Int, urgent: Bool = true) {
        SoundEngine.shared.speak(useCantonese ? cantonese : mandarin, seat: seat, urgent: urgent)
        scene.talk(seat, seconds: 0.25 + 0.2 * Float(mandarin.count))
    }

    private func tileName(_ k: TileKind) -> String { useCantonese ? k.cantoneseName : k.name }

    private func play(_ events: [GameEvent]) async {
        for e in events {
            if Task.isCancelled { return }
            switch e {
            case .handStarted(let info):
                handNumber = info.handNumber
                dealer = info.dealer
                roundWind = info.roundWind
                scene.wildKind = info.wildKind
                keyTiles = info.wildKind.map { [KeyTile(label: rules.scoring == .hangzhou ? "财神" : "癞子", kind: $0)] } ?? []
                readySeats = []
                wallRemaining = info.wallTiles.count - rules.deadWallSize
                phase = .waiting
                scene.setWinds(dealer: info.dealer)
                scene.setTurn(nil)
                hint = scene.handTable ? (autoPlay ? "洗牌" : "用手指在桌上搓，一起洗牌") : "洗牌中…"
                await scene.playShuffleAndBuild(wallTiles: info.wallTiles, dealer: info.dealer, dice: info.dice)
                hint = "\(names[info.dealer])（庄）掷骰"
                var flick: SIMD2<Float>?
                if scene.handTable, info.dealer == humanSeat, !autoPlay {
                    hint = "你坐庄：往上一滑，把骰子抛出去"
                    phase = .dice
                    Task { [weak self] in try? await Task.sleep(for: .seconds(8)); self?.flickDice(nil) }      // 不滑就自己抛
                    flick = await withCheckedContinuation { self.diceContinuation = $0 }
                    phase = .waiting
                    hint = nil
                }
                if Task.isCancelled { return }
                await scene.rollDice(info.dice, dealer: info.dealer, byHand: flick)
                diceText = "\(info.dice[0]) + \(info.dice[1]) = \(info.dice.reduce(0, +))"
                hint = nil
                try? await Task.sleep(for: .seconds(0.4))
                diceText = nil

            case .dealt(let seat, let tiles):
                wallRemaining -= tiles.count
                await scene.animateDeal(seat: seat, tiles: tiles)

            case .drew(let seat, let tile, _):
                wallRemaining -= 1
                turnSeat = seat
                scene.setTurn(seat)
                await scene.animateDraw(seat: seat, tile: tile)

            case .flowerRevealed(let seat, let tile):
                callout(seat, "补花", big: false)
                say("补花", "補花", seat: seat, urgent: false)
                await scene.animateFlower(seat: seat, tile: tile)

            case .handSorted(let seat):
                scene.sortHand(seat: seat)
                if seat == 3 { await scene.waitForSorting() }      // 等大家把牌理好

            case .exchanged(let offset, let given):
                let dir = [1: "换给下家", 2: "对家互换", 3: "换给上家"][offset] ?? ""
                hint = "换三张：\(dir)"
                await scene.animateExchange(given: given, offset: offset)
                hint = nil

            case .missingSuitChosen(let seat, let suit):
                missingSuits[seat] = suit
                callout(seat, "缺\(suit.name)", big: false)
                if seat == 3 { try? await Task.sleep(for: .seconds(0.8)) }

            case .discarded(let seat, let tile):
                turnSeat = seat
                SoundEngine.shared.speak(tileName(tile.kind), seat: seat)
                scene.talk(seat, seconds: 0.6)
                await scene.animateDiscard(seat: seat, tile: tile)

            case .claimed(let seat, let option, let meld, let from):
                let text: String
                switch option {
                case .chi: text = "吃"; say("吃", "上", seat: seat)
                case .pong: text = "碰"; say("碰", "碰", seat: seat)
                case .kong: text = "杠"; say("杠", "槓", seat: seat)
                case .win: text = "胡"
                }
                callout(seat, text)
                turnSeat = seat
                scene.setTurn(seat)
                await scene.animateClaim(seat: seat, meld: meld, from: from)

            case .kongDeclared(let seat, let meld):
                let text = meld.isConcealed ? "暗杠" : "补杠"
                callout(seat, text)
                say("杠", "槓", seat: seat)
                await scene.animateKong(seat: seat, meld: meld)

            case .passed:
                break

            case .indicatorRevealed(let kind, let tile, let target):
                switch kind {
                case .dora: keyTiles.append(KeyTile(label: "宝牌", kind: target))
                case .gold: scene.wildKind = target; keyTiles = [KeyTile(label: "金", kind: target)]; wallRemaining -= 1
                case .laizi: scene.wildKind = target; keyTiles = [KeyTile(label: "赖子", kind: target)]; wallRemaining -= 1
                case .chicken: keyTiles = [KeyTile(label: target == TileKind(.tiao, 1) ? "金鸡" : "翻牌鸡", kind: target)]
                }
                await scene.animateIndicator(tile)
                if kind == .chicken { hint = target == TileKind(.tiao, 1) ? "翻到九条，幺鸡变金鸡" : "翻鸡：\(target.name)也算鸡"; try? await Task.sleep(for: .seconds(1.4)); hint = nil }

            case .readyDeclared(let seat):
                readySeats.insert(seat)
                callout(seat, readyWord)
                say(rules.scoring == .riichi ? "立直" : rules.scoring == .shanghai ? "敲" : "听了", "聽", seat: seat)
                await scene.animateReady(seat: seat, stick: rules.scoring == .riichi)

            case .loneKong(let seat, let tile):
                callout(seat, tile.kind == .red ? "红中杠" : "赖子杠", big: false)
                say(tile.kind == .red ? "红中杠" : "赖子杠", "槓", seat: seat)
                await scene.animateFlower(seat: seat, tile: tile)

            case .openingWin(let seat, let list):
                callout(seat, list.joined(separator: " "), big: false)
                say(list.joined(separator: "，"), "", seat: seat, urgent: false)
                try? await Task.sleep(for: .seconds(1.2))

            case .treasureSet(let seat, let kind):
                if seat == humanSeat { keyTiles = [KeyTile(label: "宝", kind: kind)] } else { callout(seat, "看宝", big: false) }

            case .won(let record):
                let text: String
                if record.isRobKong { text = "抢杠胡" }
                else if record.isSelfDraw { text = "自摸" }
                else { text = rules.scoring == .riichi ? "荣和" : "胡" }
                callout(record.seat, text)
                if record.isSelfDraw { say("自摸", "自摸", seat: record.seat) } else { say(rules.scoring == .riichi ? "荣" : "胡了", "食糊", seat: record.seat) }
                wonSeats.insert(record.seat)
                await scene.animateWin(record)
                try? await Task.sleep(for: .seconds(0.8))

            case .horsesRevealed(let seat, let tiles, let hits):
                let hitIDs = Set(hits.map(\.id))
                horseShow = HorseShow(seat: seat, total: tiles.count, hits: hitIDs)
                let bird = rules.scoring == .changsha
                say(bird ? "扎鸟" : "抓马", "捉馬", seat: seat, urgent: false)
                await scene.animateHorses(tiles, hits: hits, seat: seat) { [weak self] t in self?.horseShow?.tiles.append(t) }
                let points = rules.horseAllHit ? tiles.reduce(0) { $0 + ($1.kind.isNumbered ? $1.kind.rank : 10) } : hits.count
                horseShow?.summary = bird ? (points > 0 ? "中 \(points) 鸟，那份翻倍" : "没中鸟") : points > 0 ? "中 \(points) 马，得分 ×\(points + 1)" : "没中马"
                try? await Task.sleep(for: .seconds(1.8))
                horseShow = nil

            case .scoreChanged(let change):
                for s in 0..<4 where change.deltas[s] != 0 {
                    let f = ScoreFloat(seat: s, delta: change.deltas[s])
                    floats.append(f)
                    Task { [weak self] in
                        try? await Task.sleep(for: .seconds(2.0))
                        self?.floats.removeAll { $0.id == f.id }
                    }
                }
                scores = game.players.map(\.score)

            case .handEnded(let result):
                scores = game.players.map(\.score)
                turnSeat = nil
                scene.setTurn(nil)
                var show = Set(result.wins.map(\.seat))
                if result.isExhaustiveDraw {                                      // 要验牌的玩法才摊开，别的都扣着
                    if [.sichuan, .guiyang].contains(rules.scoring) { show = [0, 1, 2, 3] }
                    if rules.scoring == .riichi { show = Set((0..<4).filter { s in game.players[s].ready || result.notes.contains { $0.hasPrefix("听牌") && $0.contains(names[s]) } }) }
                }
                scene.revealAll(hands: result.finalHands, show: show)
                if result.isExhaustiveDraw {
                    callout(humanSeat, "流局", big: true)
                }
                try? await Task.sleep(for: .seconds(1.6))
                if !autoPlay || ProcessInfo.processInfo.environment["MJ_RECORD"] != nil { PlayerRecord.shared.add(result, seat: humanSeat, variant: rules.variant) }
                phase = .handOver(result)
            }
        }
    }
}

/// 调试输出；设了 MJ_LOG 就同时写进那个文件（模拟器控制台不可靠）。
private func debugLog(_ t: String) {
    print(t)
    #if targetEnvironment(simulator)
    guard let p = ProcessInfo.processInfo.environment["MJ_LOG"] else { return }
    if !FileManager.default.fileExists(atPath: p) { FileManager.default.createFile(atPath: p, contents: nil) }
    if let h = FileHandle(forWritingAtPath: p) { h.seekToEndOfFile(); h.write(Data((t + "\n").utf8)); try? h.close() }
    #endif
}
