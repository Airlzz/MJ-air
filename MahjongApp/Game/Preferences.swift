import Foundation
import MahjongCore

/// 所有设置项。存在本机，改了马上生效。
enum Pref {
    static let defaults: [String: Any] = [
        "sfxOn": true, "voiceOn": true, "ambientOn": true,
        "sfxVolume": 0.9, "voiceVolume": 0.9, "ambientVolume": 0.5,
        "dialect": "auto", "pace": 1, "oneTap": false, "showWaits": true, "haptics": true, "nickname": "我", "chatter": true, "renderWidth": -1, "frameRate": 60, "coolDown": true, "handWash": false,
        "tileSize": 1.5, "tileSpot": 0, "musicOn": true, "musicVolume": 0.4,
    ]
    static func register() { UserDefaults.standard.register(defaults: defaults) }
    static var d: UserDefaults { .standard }
    /// 手搓洗牌（木桌、手抛骰子），还是自动麻将机。
    static var handWash: Bool { ProcessInfo.processInfo.environment["MJ_WASH"].map { $0 == "1" } ?? d.bool(forKey: "handWash") }
    static var speed: Double { [0.8, 1.0, 1.35][min(2, max(0, d.integer(forKey: "pace")))] }
    /// 自己手牌的大小（1 = 跟别人的一样大）和位置（-1 靠左、0 居中、1 靠右）。
    static let tileSizes: ClosedRange<Double> = 1.0...1.7
    static var tileSize: Float { Float(min(tileSizes.upperBound, max(tileSizes.lowerBound, d.double(forKey: "tileSize")))) }
    static var tileSpot: Int { min(1, max(-1, d.integer(forKey: "tileSpot"))) }
    static var nickname: String {
        let n = (d.string(forKey: "nickname") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "我" : String(n.prefix(8))
    }
    static var lastVariant: VariantID? {
        get { d.string(forKey: "lastVariant").flatMap(VariantID.init) }
        set { d.set(newValue?.rawValue, forKey: "lastVariant") }
    }
    static func reset() { for k in defaults.keys where k != "nickname" { d.removeObject(forKey: k) }; d.removeObject(forKey: "cameraMode") }
}

/// 本机战绩。只记自己动手打的局，托管的不算。
struct HandLog: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var variant: VariantID
    var delta: Int
    var won: Bool
    var selfDraw: Bool
    var fan: Int
    var draw: Bool
}

@MainActor
@Observable
final class PlayerRecord {
    static let shared = PlayerRecord()
    private(set) var hands = 0
    private(set) var wins = 0
    private(set) var selfDraws = 0
    private(set) var best = 0
    private(set) var bestFan = 0
    private(set) var recent: [HandLog] = []

    private struct Saved: Codable { var hands, wins, selfDraws, best, bestFan: Int; var recent: [HandLog] }
    private init() {
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["MJ_DEMO"] != nil {       // 调试：看个人主页排版用的假数据，不存盘
            var g = SystemRandomNumberGenerator()
            let kinds: [VariantID] = [.hongzhong112, .hongzhong112, .hongzhong112, .sichuanBloodBattle, .sichuanBloodBattle, .guobiao]
            recent = (0..<60).map { i in
                let w = Int.random(in: 0..<10, using: &g) < 3, v = kinds.randomElement()!
                return HandLog(date: .now.addingTimeInterval(Double(-i) * 1500), variant: v, delta: w ? [15, 30, 60, 120].randomElement()! : -[0, 5, 10, 20, 40].randomElement()!, won: w, selfDraw: w && Bool.random(), fan: w ? Int.random(in: 1...6) : 0, draw: false)
            }
            (hands, wins, selfDraws, best, bestFan) = (68, 19, 8, 120, 6)
            return
        }
        #endif
        guard let data = UserDefaults.standard.data(forKey: "record"), let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        (hands, wins, selfDraws, best, bestFan, recent) = (s.hands, s.wins, s.selfDraws, s.best, s.bestFan, s.recent)
    }
    private func save() {
        let s = Saved(hands: hands, wins: wins, selfDraws: selfDraws, best: best, bestFan: bestFan, recent: recent)
        UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: "record")
    }
    func add(_ r: HandResult, seat: Int, variant: VariantID) {
        let w = r.wins.first { $0.seat == seat }
        hands += 1
        if let w { wins += 1; if w.isSelfDraw { selfDraws += 1 }; bestFan = max(bestFan, w.evaluation.cappedFan) }
        best = max(best, r.deltas[seat])
        recent.insert(HandLog(date: .now, variant: variant, delta: r.deltas[seat], won: w != nil, selfDraw: w?.isSelfDraw ?? false,
                              fan: w?.evaluation.cappedFan ?? 0, draw: r.isExhaustiveDraw), at: 0)
        recent = Array(recent.prefix(60))
        save()
    }
    func clear() { (hands, wins, selfDraws, best, bestFan, recent) = (0, 0, 0, 0, 0, []); save() }
    var winRate: String { hands == 0 ? "—" : "\(Int((Double(wins) / Double(hands) * 100).rounded()))%" }
    /// 离下一个称号还差几局；到顶了是 nil。
    var next: (title: String, left: Int, progress: Double)? {
        let steps = [(0, "新来的"), (1, "生面孔"), (20, "熟客"), (100, "老牌友"), (300, "镇店之宝")]
        guard let i = steps.firstIndex(where: { $0.0 > hands }) else { return nil }
        let from = steps[i - 1].0
        return (steps[i].1, steps[i].0 - hands, Double(hands - from) / Double(steps[i].0 - from))
    }
    /// 等级：打一局 10 点，胡了再加 15，自摸再加 5。越往上越慢。
    private var points: Int { hands * 10 + wins * 15 + selfDraws * 5 }
    private static func need(_ l: Int) -> Int { 15 * l * (l - 1) }
    var level: Int { var l = 1; while l < 99, points >= Self.need(l + 1) { l += 1 }; return l }
    var levelProgress: Double { let l = level; return l >= 99 ? 1 : Double(points - Self.need(l)) / Double(Self.need(l + 1) - Self.need(l)) }
    /// 今日目标：打三局、胡一把、自摸一次。只是个小目标，没有奖励，也不催人。
    struct Goal: Identifiable { let name: String, now: Int, goal: Int; var done: Bool { now >= goal }; var id: String { name } }
    var today: [Goal] {
        let t = recent.filter { Calendar.current.isDateInToday($0.date) }
        return [Goal(name: "打三局", now: min(3, t.count), goal: 3), Goal(name: "胡一把", now: min(1, t.filter(\.won).count), goal: 1), Goal(name: "自摸", now: min(1, t.filter(\.selfDraw).count), goal: 1)]
    }
    var title: String {
        switch hands { case 0: return "新来的"; case ..<20: return "生面孔"; case ..<100: return "熟客"; case ..<300: return "老牌友"; default: return "镇店之宝" }
    }
}
