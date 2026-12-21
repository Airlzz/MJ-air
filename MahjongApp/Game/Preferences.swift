import Foundation
import MahjongCore

/// 所有设置项。存在本机，改了马上生效。
enum Pref {
    static let defaults: [String: Any] = [
        "sfxOn": true, "voiceOn": true, "ambientOn": true,
        "sfxVolume": 0.9, "voiceVolume": 0.9, "ambientVolume": 0.5,
        "dialect": "auto", "quality": 1, "pace": 1, "oneTap": false, "showWaits": true, "haptics": true, "nickname": "我",
    ]
    static func register() { UserDefaults.standard.register(defaults: defaults) }
    static var d: UserDefaults { .standard }
    static var speed: Double { [0.8, 1.0, 1.35][min(2, max(0, d.integer(forKey: "pace")))] }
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
    var title: String {
        switch hands { case 0: return "新来的"; case ..<20: return "生面孔"; case ..<100: return "熟客"; case ..<300: return "老牌友"; default: return "镇店之宝" }
    }
}
