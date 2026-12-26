import SwiftUI
import MahjongCore

struct Callout: Identifiable, Equatable {
    let id = UUID()
    let seat: Int
    let text: String
    let big: Bool
}

/// 头顶冒出来的表情。
struct Bubble: Identifiable, Equatable { let id = UUID(); let seat: Int; let icon: String }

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
    /// 一场打完，看总账。
    case matchOver(MatchLog, reason: String)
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
    /// 现在的视角（按钮、名牌位置跟着它变）。
    private(set) var viewing: CameraMode = .lookUp
    private var seated: CameraMode = .lookUp
    /// 桌上最新打出来的那张牌：在名牌旁边放大显示，手机小也不会漏看。
    private(set) var latest: (seat: Int, tile: Tile)?
    private(set) var game: MahjongGame

    let humanSeat = 0
    var names: [String]
    private var ais: [MahjongAI]
    private var humanStandIn = MahjongAI(personality: AIPersonality.presets[0])
    private var rng: SeededRandom

    // 界面状态
    var loading = true
    var phase: HumanPhase = .waiting {
        didSet {          // 牌局停下来等你想、等你看结算时，画面可以省着点画
            if case .waiting = phase { scene.pausing = false } else if case .dice = phase { scene.pausing = false } else { scene.pausing = true }
        }
    }
    var callouts: [Callout] = []
    var floats: [ScoreFloat] = []
    var bubbles: [Bubble] = []
    // 聊天
    var chatLines: [ChatLine] = []
    var unread = 0
    var chatOpen = false { didSet { if chatOpen { unread = 0 } } }
    /// 头顶上冒出来的那句话。
    var speech: [Int: String] = [:]
    /// 不想看他说话的座位。
    var muted: Set<Int> = []
    // 场次
    private(set) var rounds = 0
    private(set) var log: MatchLog
    /// 单机时电脑牌友的投票；联机时看 link.ballot。
    private var localBallot: Ballot?
    var ballot: Ballot? { link?.ballot ?? localBallot }
    private(set) var toast: String?
    private(set) var sipping = false
    @ObservationIgnored private var redealing = false
    @ObservationIgnored private var toastID = 0
    @ObservationIgnored private var refusedAt = Date.distantPast
    var scores: [Int]
    var dealer = 0
    var turnSeat: Int?
    var wallRemaining = 0
    /// 东北：这局的宝定了没有。
    @ObservationIgnored private var treasured = false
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
    @ObservationIgnored private var lastChat: TimeInterval = -99
    @ObservationIgnored private var lastEmote: TimeInterval = -99
    @ObservationIgnored private var met: Set<Int> = []
    @ObservationIgnored private var waitsCache: (key: [Int], waits: [TileKind]) = ([], [])

    /// 联机时牌局在服务器上，这里只演动画、报操作。
    let link: RoomLink?
    private(set) var askSeconds = 0
    private(set) var askUntil: Date?
    @ObservationIgnored private var askTurn = 0
    @ObservationIgnored private var netWaits: [TileKind] = []
    @ObservationIgnored private var idle: Task<Void, Never>?

    private var humanContinuation: CheckedContinuation<PlayerDecision, Never>?
    private var nextHandContinuation: CheckedContinuation<Void, Never>?
    private var loopTask: Task<Void, Never>?

    init(rules: RuleSet, scene: TableScene, link: RoomLink? = nil) {
        self.rules = rules
        self.link = link
        self.scene = scene
        let seed = UInt64.random(in: .min ... .max)      // 系统级真随机，不用时间当种子
        self.rng = SeededRandom(seed: .random(in: .min ... .max))
        let seatNames = (0..<4).map(Cast.name)
        self.names = seatNames
        self.game = MahjongGame(rules: rules, seed: seed, names: seatNames, dealer: 0)
        scene.quietWins = rules.quietWins; scene.showsKong = rules.showsConcealedKong
        self.scores = Array(repeating: rules.startingScore, count: 4)
        self.rounds = link?.room?.rules.totalRounds ?? rules.totalRounds
        self.log = MatchLog(start: rules.startingScore)
        self.ais = [
            MahjongAI(personality: AIPersonality.presets[0]),
            MahjongAI(personality: AIPersonality.presets[0]),
            MahjongAI(personality: AIPersonality.presets[2]),
            MahjongAI(personality: AIPersonality.presets[1]),
        ]
        game.trueRandom = true
        applyPreferences()
    }

    var useCantonese: Bool { SoundEngine.shared.voiceLanguage == "zh-HK" }

    // MARK: - 启动

    func start() {
        guard loopTask == nil else { return }
        scene.pausing = false          // 上一桌可能停在“等你出牌”时离开的
        loopTask = Task { [weak self] in
            guard let self else { return }
            SoundEngine.shared.start()
            await self.scene.buildRoom()
            self.scene.setTable(hand: self.link?.room?.handWash ?? Pref.handWash)
            await self.scene.prepareTiles(self.rules.tileSet.makeTiles())
            self.setCamera((UserDefaults.standard.object(forKey: "cameraMode") as? Int).flatMap(CameraMode.init) ?? .lookUp, keep: false)
            self.loading = false
            let env = ProcessInfo.processInfo.environment
            if env["MJ_PLAY"] != nil {
                self.autoPlay = true
                if let m = env["MJ_MODE"].flatMap(Int.init).flatMap(CameraMode.init) { self.setCamera(m, keep: false) }
                if let v = env["MJ_SPEED"].flatMap(Double.init) { self.scene.animator.speed = v }
                self.scene.logFrames = true
            }
            if self.link != nil { await self.remoteLoop() } else { await self.mainLoop() }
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
        scene.applyRack()
        if link == nil { names[humanSeat] = Pref.nickname; SoundEngine.shared.seatVoices = [nil, nil, nil, nil] }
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
        idle?.cancel()
        localBallot = nil
        link?.stopReading()
        humanContinuation?.resume(returning: .pass)
        humanContinuation = nil
        nextHandContinuation?.resume()
        nextHandContinuation = nil
        flickDice(nil)
    }

    // MARK: - 联机

    private func remoteLoop() async {
        guard let link else { return }
        link.seated = true
        defer { link.seated = false }
        link.onSaid = { [weak self] s, k in self?.heard(k, from: s) }
        link.onChat = { [weak self] s, t in self?.received(t, from: s) }
        link.send(.say(scene.looks[humanSeat].wire))
        if let r = link.room { apply(r) }
        /// 上一条牌局消息的序号；synced = 手上的牌局是完整的（见过开局或快照）。
        var lastSeq: Int?, synced = false
        while !Task.isCancelled, let m = await link.next() {
            switch m {
            case .room(let r): apply(r)
            case .batch(let b):
                idle?.cancel()
                clearAsk()
                let opening = b.events.contains(where: { if case .handStarted = $0 { return true }; return false })
                if !opening, !synced || (lastSeq.map { b.seq > $0 + 1 } ?? false) {
                    debugLog("MJ NET 漏了消息（\(lastSeq ?? -1) → \(b.seq)），重新要一份牌局")
                    synced = false
                    link.resync()
                    continue
                }
                synced = true; lastSeq = b.seq
                if opening {
                    scene.forgetFaces()
                    wonSeats = []; missingSuits = [nil, nil, nil, nil]; readySeats = []; keyTiles = []
                }
                for e in b.events { scene.learn(e.knownTiles) }
                netWaits = []
                // 手机慢了几拍就把动作放快，别越落越远
                scene.animator.speed = Pref.speed * [1, 1.35, 1.8, 2.6][min(3, link.backlog)]
                await play(b.events)
                if Task.isCancelled { return }
                scores = b.scores
                netWaits = b.waits
                link.send(.seen(seq: b.seq))
                ponder()
            case .snapshot(let t, let sc, let w):
                idle?.cancel()
                clearAsk()
                handNumber = t.start.handNumber; dealer = t.start.dealer; roundWind = t.start.roundWind; wallRemaining = t.wallRemaining
                scores = sc; netWaits = w
                treasured = t.seats.contains(where: \.ready)
                missingSuits = t.seats.map(\.missing)
                wonSeats = Set(t.seats.indices.filter { t.seats[$0].won }); readySeats = Set(t.seats.indices.filter { t.seats[$0].ready })
                keyTiles = []
                if rules.scoring == .riichi { keyTiles = t.indicators.map { KeyTile(label: "宝牌", kind: Riichi.dora(after: $0.kind)) } }
                else if let k = t.wildKind { keyTiles = [KeyTile(label: rules.scoring == .fuzhou ? "金" : rules.scoring == .wuhan ? "赖子" : rules.scoring == .hangzhou ? "财神" : "癞子", kind: k)] }
                else if let k = t.treasure { keyTiles = [KeyTile(label: "宝", kind: k)] }
                scene.setWinds(dealer: dealer)
                scene.restore(t)
                synced = true; lastSeq = nil
                turnSeat = t.turn
                scene.setTurn(t.turn)
                hint = nil
            case .ask(let id, let q, let sec):
                idle?.cancel()
                if case .turn(let o, _) = q, !o.discardable.isSubset(of: Set((scene.seats[0].hand + (scene.seats[0].drawn.map { [$0] } ?? [])).map(\.id))) {
                    debugLog("MJ NET 漏了消息，重新要一份牌局")
                    link.resync()
                    if link.state != .online { continue }
                }
                askTurn = id
                askSeconds = sec
                askUntil = Date().addingTimeInterval(Double(sec))
                hint = nil
                switch q {
                case .exchange: hint = "换三张：选三张同花色的牌"; exchangeSelection = []; phase = .exchange
                case .missingSuit(let s): hint = "定缺：选一门不要的花色"; phase = .missingSuit(suggested: s)
                case .turn(let o, let clear):
                    turnSeat = humanSeat
                    scene.setTurn(humanSeat)
                    phase = .turn(o)
                    hint = clear.map { "先打完缺的那门（\($0.name)）" } ?? (o.afterClaim ? "请出牌" : nil)
                    if Pref.d.bool(forKey: "haptics") { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                case .claim(let t, let o): scene.learn([t]); phase = .claim(tile: t, options: o)
                }
                if ProcessInfo.processInfo.environment["MJ_NETBOT"] != nil { robot(q, id) }
            case .askOver: clearAsk()
            case .error(let e): hint = e
            case .ballotOver(let m, let ok, let note): say(toast: ok ? "\(note)，\(m.title)" : "\(m.title)没通过：\(note)")
            case .voided:
                log.void()
                clearAsk()
                phase = .waiting
                wonSeats = []; missingSuits = [nil, nil, nil, nil]; readySeats = []; keyTiles = []
                scores = log.totals
            case .ledger(let l, let n): log = l; rounds = n
            case .matchOver(let l, let why):
                clearAsk()
                hint = nil
                log = l
                phase = .matchOver(l, reason: why)
                if ProcessInfo.processInfo.environment["MJ_NETBOT"] != nil { debugLog("MJ NET 散场 \(why) 总分 \(l.totals) 共 \(l.hands.count) 局") }
                return
            case .left(let why):
                clearAsk()
                hint = nil
                phase = .matchOver(log, reason: why.isEmpty ? "房间关了" : why)
                return
            default: break
            }
        }
    }
    /// 调试：两台模拟器自动对打时替人按按钮，走的是跟真人一样的路。
    private func robot(_ q: NetAsk, _ id: Int) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.7))
            guard let self, self.askTurn == id, self.askUntil != nil else { return }
            let holes = self.scene.wallHoles()
            if !holes.isEmpty { debugLog("MJ HOLES 联机 第\(self.handNumber)局 余\(self.wallRemaining) \(holes)") }
            let hand = self.scene.seats[0].hand + (self.scene.seats[0].drawn.map { [$0] } ?? [])
            switch q {
            case .exchange: if let g = Dictionary(grouping: hand, by: \.kind.suit).values.first(where: { $0.count >= 3 && $0[0].kind.isNumbered }) { self.decide(.exchange(Array(g.prefix(3)))) }
            case .missingSuit(let s): self.decide(.missingSuit(s))
            case .turn(let o, _):
                if !o.discardable.isSubset(of: Set(hand.map(\.id))) { debugLog("MJ NET 桌上的牌和服务器对不上 少 \(o.discardable.subtracting(hand.map(\.id)))") }
                if hand.contains(where: { $0.kind.isHidden || self.scene.shownFaces[$0.id] != $0.kind }) { debugLog("MJ NET 我的牌里有没开脸的") }
                if o.canSelfWin { self.decide(.selfWin) } else if let t = hand.first(where: { o.readyDiscards.contains($0.id) }) { self.decide(.ready(t)) }
                else if let t = hand.filter({ o.discardable.contains($0.id) }).max(by: { a, b in hand.filter { abs($0.kind.index - a.kind.index) < 2 }.count > hand.filter { abs($0.kind.index - b.kind.index) < 2 }.count }) { self.decide(.discard(t)) }
            case .claim(_, let o): self.decide(o.contains(.win) ? .claim(.win) : o.contains(.pong) ? .claim(.pong) : .pass)
            }
        }
    }
    private func apply(_ r: RoomInfo) {
        guard r.playing else { return }                          // 散场后房间还在，名字座位都空了，桌上的别跟着变
        rounds = r.rules.totalRounds
        for s in 1..<4 { if let g = r.seats[s].look.flatMap(Guise.init(wire:)) ?? r.seats[s].look.flatMap({ Persona.find($0) }).map({ Guise(who: $0.id) }), scene.looks[s] != g { Task { await scene.recast(s, g) } } }
        for s in 0..<4 { names[s] = r.seats[s].name + (r.seats[s].isBot || r.seats[s].online ? "" : "（掉线）") }
        autoPlay = r.seats[humanSeat].auto
        for s in 1..<4 where r.seats[s].isBot && r.seats[s].look == nil {                  // 电脑叫什么名字，就坐什么人
            if let p = Persona.all.first(where: { $0.name == r.seats[s].name }), scene.looks[s].who != p.id { Task { await scene.recast(s, Guise(who: p.id)) } }
        }
        SoundEngine.shared.seatVoices = r.seats.enumerated().map { k, s in k == humanSeat || s.voice.isEmpty ? nil : s.voice }
    }
    private func clearAsk() {
        askUntil = nil
        exchangeSelection = []
        selectedTileID = nil
        choosingReady = false
        scene.selected = nil
        scene.setRaised([])
        if case .handOver = phase { return }
        phase = .waiting
        hint = nil
    }
    /// 等别人的时候，让他看起来在想牌。
    private func ponder() {
        guard let s = turnSeat, s != humanSeat else { return }
        idle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.3))
            guard !Task.isCancelled else { return }
            await self?.scene.think(seat: s, seconds: 9)
        }
    }

    private func mainLoop() async {
        var events = game.startHand()
        while !Task.isCancelled {
            await play(events)
            if ProcessInfo.processInfo.environment["MJ_PLAY"] != nil, !Task.isCancelled, case .turn = game.pending {      // 调试：桌上的牌必须和引擎里的一致
                let odd = scene.wallMismatch(game.wall).filter { !(treasured && game.treasure == game.wall.tiles[$0].kind) }      // 宝扣在原处
                if !odd.isEmpty { debugLog("MJ HOLES 单机 第\(handNumber)局 牌墙跟引擎对不上 \(odd)") }
                if game.wall.remaining != wallRemaining { debugLog("MJ HOLES 单机 第\(handNumber)局 余几张不对 显示 \(wallRemaining) 实际 \(game.wall.remaining)") }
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
                if rounds > 0, log.hands.count >= rounds {           // 打满了：看总账，再来一场就从头算
                    phase = .matchOver(log, reason: "\(rounds) 局打完了")
                    if ProcessInfo.processInfo.environment["MJ_PLAY"] != nil { debugLog("MJ MATCH \(log.totals) 局数 \(log.hands.count)") }
                    await withCheckedContinuation { self.nextHandContinuation = $0 }
                    if Task.isCancelled { return }
                    rounds = rules.totalRounds
                    log = MatchLog(start: rules.startingScore)
                    game = MahjongGame(rules: rules, seed: .random(in: .min ... .max), names: names, dealer: Int.random(in: 0..<4))
                    game.trueRandom = true
                    scores = game.players.map(\.score)
                    clean()
                    events = game.startHand()
                    continue
                }
                clean()
                game.reseed(.random(in: .min ... .max))
                events = game.startNextHand()
                continue
            }
            events = await step()
            if redealing {
                redealing = false
                if case .handOver = game.pending { continue }
                log.void()
                clean()
                hint = nil
                events = game.redeal()
                scores = game.players.map(\.score)
            }
        }
    }
    private func clean() {
        phase = .waiting
        wonSeats = []
        missingSuits = [nil, nil, nil, nil]
        readySeats = []
        keyTiles = []
        exchangeSelection = []
        selectedTileID = nil
        choosingReady = false
        scene.setRaised([])
    }

    // MARK: - 投票

    /// 还剩几局；不限局数时是 nil。
    var roundsLeft: Int? { rounds > 0 ? max(0, rounds - log.hands.count) : nil }

    func propose(_ m: Motion) {
        guard ballot == nil else { return }
        if let link { link.send(.propose(m)); return }
        if case .redeal = m {
            if case .handOver = phase { return }
            guard Date().timeIntervalSince(refusedAt) > 20 else { say(toast: "刚被否决过，等一会儿再提"); return }
        }
        localBallot = Ballot(id: 1, motion: m, from: 0, votes: [true, nil, nil, nil], seconds: 20)
        Task { [weak self] in
            for s in [1, 2, 3].shuffled() {
                try? await Task.sleep(for: .seconds(.random(in: 0.5...1.3)))
                guard let self, self.localBallot != nil, self.loopTask?.isCancelled == false else { return }
                // 手里牌正好的人舍不得重洗
                var yes = true
                if case .redeal = m {
                    let p = self.game.players[s], w = self.game.wildKind
                    let far = HandAnalyzer.shanten(TileCounts(p.hand.map(\.kind).filter { $0 != w && !$0.isFlower }), jokers: p.hand.filter { $0.kind == w }.count, meldCount: p.melds.count, rules: self.rules)
                    yes = far > 1 && !self.wonSeats.contains(s)
                }
                self.localBallot?.votes[s] = yes
                self.scene.characters[s].setNod(yes ? -0.12 : 0)
                self.show(Emote.find(yes ? "smile" : "no")!, seat: s)
                if !yes {
                    try? await Task.sleep(for: .seconds(0.7))
                    self.localBallot = nil
                    self.refusedAt = Date()
                    self.say(toast: "\(self.names[s]) 不同意，这局接着打")
                    self.scene.characters[s].setNod(0)
                    return
                }
                try? await Task.sleep(for: .seconds(0.2))
                self.scene.characters[s].setNod(0)
            }
            try? await Task.sleep(for: .seconds(0.4))
            guard let self, self.localBallot != nil else { return }
            self.localBallot = nil
            self.say(toast: "全部同意，\(m.title)")
            switch m {
            case .extend(let n): self.rounds += n
            case .redeal:
                self.redealing = true
                let c = self.humanContinuation
                self.humanContinuation = nil
                c?.resume(returning: .pass)
            }
        }
    }
    func vote(_ yes: Bool) { if let b = link?.ballot { link?.send(.vote(id: b.id, yes: yes)) } }

    func say(toast t: String) {
        toastID += 1
        let id = toastID
        toast = t
        Task { [weak self] in try? await Task.sleep(for: .seconds(2.6)); if self?.toastID == id { self?.toast = nil } }
    }

    // MARK: - 聊天、喝水

    static let phrases = ["快点吧，等到花儿都谢了", "这把稳了", "别急，让我想想", "你这牌打得真好", "谁有我要的牌啊", "手气太差了", "再来一局", "等我一下，马上回来", "网不好，见谅", "打得不错，再接再厉"]
    func chat(_ text: String) {
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !t.isEmpty else { return }
        post(ChatFilter.clean(t), from: humanSeat)
        if let link { link.send(.chat(ChatFilter.clean(t))); return }
        guard Double.random(in: 0...1) < 0.75 else { return }                 // 单机：牌友搭个腔
        let s = Int.random(in: 1...3), back = ["哈哈", "是吗，看牌说话", "少说话，多打牌", "你先别得意", "行行行", "这把我也不差", "嗯，有道理", "快出牌", "你猜我听什么"].randomElement()!
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(.random(in: 1.2...2.6)))
            guard let self, self.loopTask?.isCancelled == false else { return }
            self.post(back, from: s)
            self.scene.talk(s, seconds: 1.2)
        }
    }
    private func received(_ t: String, from s: Int) {
        guard (1..<4).contains(s), !muted.contains(s) else { return }
        post(ChatFilter.clean(t), from: s)
        scene.talk(s, seconds: Float(min(3, 0.5 + 0.12 * Double(t.count))))
    }
    private func post(_ t: String, from s: Int) {
        chatLines.append(ChatLine(seat: s, name: names[s], text: t))
        if chatLines.count > 120 { chatLines.removeFirst(20) }
        if !chatOpen, s != humanSeat { unread += 1 }
        speech[s] = t
        Task { [weak self] in try? await Task.sleep(for: .seconds(3.4)); if self?.speech[s] == t { self?.speech[s] = nil } }
    }
    func drink() {
        guard !sipping else { return }
        sipping = true
        link?.send(.say("w:"))
        Task { [weak self] in await self?.scene.drinkWater(0); self?.sipping = false }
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
            if think * mood > 2.2 { chat(["c_think1", "c_think2"], seat: seat, chance: 0.3) }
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
            let nag = Task { [weak self] in                       // 你想太久，牌友会催
                for wait in [16.0, 28.0] {
                    try? await Task.sleep(for: .seconds(wait))
                    if Task.isCancelled { return }
                    self?.chat(["c_hurry1", "c_hurry2", "c_hurry3"], seat: Int.random(in: 1...3), chance: 0.8)
                }
            }
            let d = await withCheckedContinuation { self.humanContinuation = $0 }
            nag.cancel()
            if Task.isCancelled || redealing { return [] }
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
        if let link {
            guard askUntil != nil else { return }
            SoundEngine.shared.play(.button)
            link.send(.decide(turn: askTurn, d))
            clearAsk()
            return
        }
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
        if let link { link.send(.nextHand); phase = .waiting; hint = "等其他人…"; return }
        nextHandContinuation?.resume()
        nextHandContinuation = nil
    }

    func setAutoPlay(_ on: Bool) {
        if let link { link.send(.auto(on)); return }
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

    /// 俯视和座位视角来回切。
    func flipCamera() {
        if scene.cameraMode == .overhead { setCamera(seated) } else {
            setCamera(.overhead)
        }
    }

    func setCamera(_ m: CameraMode, keep: Bool = true) {
        viewing = m
        if m.isFirstPerson { seated = m }
        scene.applyCamera(m)
        if keep, m != .free { UserDefaults.standard.set(m.rawValue, forKey: "cameraMode") }      // 下次进来还用这个视角
    }

    /// 我当前听什么（界面提示用）。
    var humanWaits: [TileKind] {
        if link != nil { return netWaits }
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

    /// 联机时的快捷短语：自己念，也发给别人。
    func shout(_ key: String) { if let t = VoiceLine.table[key]?.zh { post(t, from: humanSeat) }; say(key, seat: humanSeat); link?.send(.say(key)) }

    /// 做个表情：人物真的做出来，头顶冒个图标，同桌也看得到。
    func emote(_ e: Emote) {
        guard scene.animator.time - lastEmote > 1.2 else { return }              // 别刷屏
        lastEmote = scene.animator.time
        show(e, seat: humanSeat)
        if link != nil { link?.send(.say("e:" + e.id)); return }
        // 电脑牌友也会有反应
        let who = Int.random(in: 1...3), back = Self.answers[e.id] ?? ["smile", "doubt", "hmm"]
        guard Double.random(in: 0...1) < 0.7 else { return }
        react(who, back, after: Double.random(in: 0.7...1.6))
    }
    private static let answers: [String: [String]] = [
        "laugh": ["laugh", "scorn", "smile"], "smirk": ["scorn", "angry", "doubt"], "wink": ["shock", "wink", "blank"], "kiss": ["shock", "scorn", "kiss"], "tongue": ["angry", "tongue", "blank"],
        "shock": ["smirk", "laugh"], "doubt": ["smirk", "smile", "blank"], "angry": ["pity", "tongue", "laugh"], "grit": ["laugh", "smirk"], "cry": ["laugh", "pity", "smirk"], "pity": ["smile", "scorn"],
        "blank": ["blank", "laugh"], "scorn": ["angry", "puff"], "puff": ["laugh", "tongue"], "sleepy": ["sleepy", "angry"], "no": ["doubt", "cry"],
    ]
    private func react(_ seat: Int, _ ids: [String], after: Double) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(after))
            guard let self, self.loopTask?.isCancelled == false, let e = ids.randomElement().flatMap(Emote.find) else { return }
            self.show(e, seat: seat)
        }
    }
    private func show(_ e: Emote, seat: Int) {
        guard seat < scene.characters.count else { return }
        scene.characters[seat].play(e, seconds: 2.8)
        let b = Bubble(seat: seat, icon: e.icon)
        bubbles.removeAll { $0.seat == seat }
        bubbles.append(b)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            self?.bubbles.removeAll { $0.id == b.id }
        }
    }
    /// 同桌发来的：表情、他自己的样子，或者一句话。
    private func heard(_ k: String, from s: Int) {
        debugLog("MJ HEARD \(s) \(k)")
        guard (1..<4).contains(s) else { return }
        if k == "w:" { Task { await scene.drinkWater(s) }; return }
        if muted.contains(s), !k.hasPrefix("L:") { return }
        if k.hasPrefix("e:") { if let e = Emote.find(String(k.dropFirst(2))) { show(e, seat: s) } }
        else if k.hasPrefix("L:") {
            guard let l = Guise(wire: k) else { return }
            Task { await scene.recast(s, l) }
            if met.insert(s).inserted { link?.send(.say(scene.looks[humanSeat].wire)) }      // 他可能刚坐下，还没收到我的
        } else { if let t = VoiceLine.table[k]?.zh { post(t, from: s) }; say(k, seat: s, urgent: false) }
    }

    private func say(_ key: String, seat: Int, urgent: Bool = true) {
        let t = SoundEngine.shared.say(key, seat: seat, urgent: urgent)
        if t > 0 { scene.talk(seat, seconds: Float(t)) }
    }
    /// 牌友闲聊。别太话痨：两句之间至少隔 25 秒。
    private func chat(_ keys: [String], seat: Int, chance: Double) {
        guard link == nil, Pref.d.bool(forKey: "chatter"), seat != humanSeat, Double.random(in: 0...1) < chance, scene.animator.time - lastChat > 25 else { return }
        lastChat = scene.animator.time
        let key = keys.randomElement()!
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Double.random(in: 0.9...1.6)))
            guard let self, !Task.isCancelled, self.loopTask?.isCancelled == false else { return }
            self.say(key, seat: seat, urgent: false)
        }
    }

    private func play(_ events: [GameEvent]) async {
        for e in events {
            if Task.isCancelled { return }
            log.note([e])
            switch e {
            case .handStarted(let info):
                latest = nil
                handNumber = info.handNumber
                dealer = info.dealer
                roundWind = info.roundWind
                scene.wildKind = info.wildKind
                keyTiles = info.wildKind.map { [KeyTile(label: rules.scoring == .hangzhou ? "财神" : "癞子", kind: $0)] } ?? []
                readySeats = []
                wallRemaining = info.wallTiles.count - rules.deadWallSize
                treasured = false
                phase = .waiting
                scene.setWinds(dealer: info.dealer)
                scene.setTurn(nil)
                hint = scene.handTable ? (autoPlay ? "洗牌" : "用手指在桌上搓，一起洗牌") : "洗牌中…"
                await scene.playShuffleAndBuild(wallTiles: info.wallTiles, dealer: info.dealer, dice: info.dice)
                hint = "\(names[info.dealer])（庄）掷骰"
                var flick: SIMD2<Float>?
                if link == nil, scene.handTable, info.dealer == humanSeat, !autoPlay, !Task.isCancelled {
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
                chat(handNumber == 1 ? ["c_hi1", "c_hi2"] : ["c_hi1"], seat: Int.random(in: 1...3), chance: handNumber == 1 ? 1 : 0.25)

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
                say("flower", seat: seat, urgent: false)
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
                latest = (seat, tile)
                say("t\(tile.kind.index)", seat: seat, urgent: false)
                await scene.animateDiscard(seat: seat, tile: tile)

            case .claimed(let seat, let option, let meld, let from):
                latest = nil
                let text: String
                switch option {
                case .chi: text = "吃"; say("chi", seat: seat)
                case .pong: text = "碰"; say("pong", seat: seat)
                case .kong: text = "杠"; say("kong", seat: seat)
                case .win: text = "胡"
                }
                callout(seat, text)
                turnSeat = seat
                scene.setTurn(seat)
                scene.react(seat, ["smile", "smirk"], after: 0.3, chance: 0.6)
                scene.react(from, ["scorn", "blank", "hmm"], after: 0.5, chance: 0.45)
                await scene.animateClaim(seat: seat, meld: meld, from: from)

            case .kongDeclared(let seat, let meld):
                let text = meld.isConcealed ? "暗杠" : "补杠"
                callout(seat, text)
                say("kong", seat: seat)
                await scene.animateKong(seat: seat, meld: meld)
                if meld.isConcealed { debugLog("MJ ANGANG 座位\(seat) \(meld.baseKind.name)") }

            case .passed:
                break

            case .indicatorRevealed(let kind, let tile, let target):
                if kind == .gold, rules.isBonus(tile.kind) {          // 福州开金翻到花：放一边，再翻下一张
                    wallRemaining -= 1
                    await scene.animateIndicator(tile, aside: true)
                    continue
                }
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
                scene.react(seat, ["smirk", "smile"], after: 0.2, seconds: 2.4)
                for s in 0..<4 where s != seat { scene.react(s, ["doubt", "hmm", "grit"], after: .random(in: 0.4...1.2), chance: 0.5) }
                callout(seat, readyWord)
                say(rules.scoring == .riichi ? "riichi" : rules.scoring == .shanghai ? "qiao" : "ready", seat: seat)
                await scene.animateReady(seat: seat, stick: rules.scoring == .riichi)

            case .loneKong(let seat, let tile):
                callout(seat, tile.kind == .red ? "红中杠" : "赖子杠", big: false)
                say(tile.kind == .red ? "redkong" : "wildkong", seat: seat)
                await scene.animateFlower(seat: seat, tile: tile)

            case .openingWin(let seat, let list):
                callout(seat, list.joined(separator: " "), big: false)
                for n in list {
                    if let k = ["四喜": "o1", "板板胡": "o2", "缺一色": "o3", "六六顺": "o4"][n] { say(k, seat: seat); try? await Task.sleep(for: .seconds(0.9)) }
                }
                try? await Task.sleep(for: .seconds(0.6))

            case .treasureSet(let seat, let kind):
                if !treasured { treasured = true; wallRemaining -= 1 }          // 头一个报听的人定宝，从牌尾扣下一张，不能再摸了
                if seat == humanSeat { keyTiles = [KeyTile(label: "宝", kind: kind)] } else { callout(seat, "看宝", big: false) }

            case .won(let record):
                let text: String
                if record.isRobKong { text = "抢杠胡" }
                else if record.isSelfDraw { text = "自摸" }
                else { text = rules.scoring == .riichi ? "荣和" : "胡" }
                callout(record.seat, text)
                if record.isSelfDraw { say("zimo", seat: record.seat) } else { say(rules.scoring == .riichi ? "ron" : "hu", seat: record.seat) }
                wonSeats.insert(record.seat)
                await scene.animateWin(record)
                chat(["c_win1", "c_win2"], seat: record.seat, chance: 0.45)
                if let loser = record.fromSeat { chat(["c_bad1", "c_bad2", "c_lose1"], seat: loser, chance: 0.5) }
                if link == nil {                    // 胡了的得意，点炮的难受，别人看热闹
                    if record.seat != humanSeat { react(record.seat, ["laugh", "smirk", "tongue", "wink"], after: 0.2) }
                    for s in 1..<4 where s != record.seat && !wonSeats.contains(s) {
                        if s == record.fromSeat { react(s, ["cry", "shock", "grit", "angry"], after: 0.5) }
                        else if Double.random(in: 0...1) < 0.5 { react(s, ["blank", "pity", "scorn", "puff", "grit"], after: Double.random(in: 0.6...1.5)) }
                    }
                }
                try? await Task.sleep(for: .seconds(0.8))

            case .horsesRevealed(let seat, let tiles, let hits):
                let hitIDs = Set(hits.map(\.id))
                horseShow = HorseShow(seat: seat, total: tiles.count, hits: hitIDs)
                let bird = rules.scoring == .changsha
                say(bird ? "bird" : "horse", seat: seat, urgent: false)
                await scene.animateHorses(tiles, hits: hits, seat: seat) { [weak self] t in self?.horseShow?.tiles.append(t) }
                let points = rules.horseAllHit ? tiles.reduce(0) { $0 + ($1.kind.isNumbered ? $1.kind.rank : 10) } : hits.count
                horseShow?.summary = bird ? (points > 0 ? "中 \(points) 鸟，那份翻倍" : "没中鸟") : points > 0 ? "中 \(points) 马，底 1 + \(points) = ×\(points + 1)" : "没中马"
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
                scores = link == nil ? game.players.map(\.score) : zip(scores, change.deltas).map(+)

            case .handEnded(let result):
                if link == nil { scores = game.players.map(\.score) }
                turnSeat = nil
                scene.setTurn(nil)
                var show = Set(result.wins.map(\.seat))
                if link == nil {                                                 // 红中、广东一起倒牌；要验牌的玩法流局才摊开；别的都扣着
                    let tenpai = Set((0..<4).filter { s in game.players[s].ready || result.notes.contains { $0.hasPrefix("听牌") && $0.contains(names[s]) } })
                    show.formUnion(rules.seatsToShow(draw: result.isExhaustiveDraw, tenpai: tenpai))
                }
                if link != nil { show = Set((0..<4).filter { s in !result.finalHands[s].contains { $0.kind.isHidden } }) }      // 服务器给了牌面的才摊开
                scene.revealAll(hands: result.finalHands, show: show)
                if result.isExhaustiveDraw {
                    callout(humanSeat, "流局", big: true)
                    say("draw", seat: Int.random(in: 1...3), urgent: false)
                }
                try? await Task.sleep(for: .seconds(show.count == 4 ? 3.4 : 1.6))          // 四家都亮了牌，留时间看
                if !autoPlay || ProcessInfo.processInfo.environment["MJ_RECORD"] != nil { PlayerRecord.shared.add(result, seat: humanSeat, variant: rules.variant) }
                phase = .handOver(result)
                if link != nil, ProcessInfo.processInfo.environment["MJ_NETBOT"] != nil {
                    debugLog("MJ NET 第 \(handNumber) 局打完 分 \(scores) 赢家 \(result.wins.map { names[$0.seat] })")
                    Task { [weak self] in try? await Task.sleep(for: .seconds(2)); self?.nextHand() }
                }
            }
        }
    }
}

/// 聊天里的脏话换成星号。
enum ChatFilter {
    private static let words = ["傻逼", "煞笔", "傻b", "操你", "草你", "妈的", "他妈", "去死", "死全家", "婊子", "贱人", "狗日", "王八蛋", "滚蛋", "垃圾人", "fuck", "shit", "bitch"]
    static func clean(_ t: String) -> String {
        var x = t
        for w in words { x = x.replacingOccurrences(of: w, with: String(repeating: "*", count: w.count), options: .caseInsensitive) }
        return x
    }
}

/// 调试输出；设了 MJ_LOG 就同时写进那个文件（模拟器控制台不可靠）。
func debugLog(_ t: String) {
    print(t)
    #if targetEnvironment(simulator)
    guard let p = ProcessInfo.processInfo.environment["MJ_LOG"] else { return }
    if !FileManager.default.fileExists(atPath: p) { FileManager.default.createFile(atPath: p, contents: nil) }
    if let h = FileHandle(forWritingAtPath: p) { h.seekToEndOfFile(); h.write(Data((t + "\n").utf8)); try? h.close() }
    #endif
}
