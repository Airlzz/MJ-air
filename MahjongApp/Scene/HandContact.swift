import Foundation
import simd
import RealityKit

/// 桌上的一张牌，给手指让路用：中心、朝向、半尺寸。
struct TileBox { var c: SIMD3<Float>, q: simd_quatf, h: SIMD3<Float> }

/// 手碰到牌要停在牌外面，不能穿过去。
/// 动作本身不知道牌在哪，所以每帧摆好姿势后再查一遍：闲着的手整只往上抬或往后退，捏牌的手一根根张开手指。
enum HandContact {
    /// 这一帧桌上所有的牌（世界坐标），由 TableScene 更新。
    @MainActor static var tiles: [TileBox] = []
    /// 手指半径。
    static let flesh: Float = 0.0065

    /// 点在（放大 r 后的）牌里有多深；不在里面是 0。
    static func depth(_ p: SIMD3<Float>, _ b: TileBox, _ r: Float) -> Float {
        let l = b.q.inverse.act(p - b.c), d = b.h + r - simd_abs(l)
        return max(0, d.min())
    }
    /// 沿着 dir 要走多远才能出来。
    static func exit(_ p: SIMD3<Float>, _ b: TileBox, _ r: Float, _ dir: SIMD3<Float>) -> Float {
        let l = b.q.inverse.act(p - b.c), v = b.q.inverse.act(dir), h = b.h + r
        guard abs(l.x) < h.x, abs(l.y) < h.y, abs(l.z) < h.z else { return 0 }
        var t = Float.infinity
        for k in 0..<3 where abs(v[k]) > 1e-4 { t = min(t, ((v[k] > 0 ? h[k] : -h[k]) - l[k]) / v[k]) }
        return t
    }

    // 调试 MJ_POKE=1：统计手指中线扎进牌里的帧数；MJ_POKE=0：关掉让路，看原来有多糟。
    static let mode = ProcessInfo.processInfo.environment["MJ_POKE"]
    @MainActor static var seen = [0, 0], poked = [0, 0], worst: [Float] = [0, 0]
    /// 正拿着的牌（座位 × 2 + 哪只手），量指尖离牌多远。
    @MainActor static var held: [Int: Entity] = [:]
    @MainActor private static var gaps: [Float] = [], tick = 0
    @MainActor static func watch(_ people: [any TablePerson], _ hands: (Int) -> [String]) {
        for (k, e) in held where k / 2 < people.count {
            guard let tip = people[k / 2].fingertip(k % 2) else { continue }
            let d = simd_length(tip - e.position)
            gaps.append(d); tick += 1
            if d > 0.045, tick % 6 == 0 { debugLog(String(format: "MJ DROP 座位%d 手%d 离牌 %.0f 毫米 ", k / 2, k % 2, d * 1000) + hands(k).joined(separator: " ")) }
        }
        if gaps.count >= 600 { let g = gaps.sorted(); debugLog(String(format: "MJ HOLD 指尖离牌 中位 %.0f，九成 %.0f，最大 %.0f 毫米", g[300] * 1000, g[540] * 1000, g[599] * 1000)); gaps = [] }
    }
    @MainActor static func note(first: Bool, _ d: Float) {
        let k = first ? 1 : 0
        seen[k] += 1; if d > 0.002 { poked[k] += 1 }; worst[k] = max(worst[k], d)
        if seen[0] >= 3000 {
            debugLog(String(format: "MJ POKE 牌友 %.2f%% 最深 %.0f 毫米，自己 %.2f%% 最深 %.0f 毫米", 100 * Float(poked[0]) / Float(max(1, seen[0])), worst[0] * 1000, 100 * Float(poked[1]) / Float(max(1, seen[1])), worst[1] * 1000))
            seen = [0, 0]; poked = [0, 0]; worst = [0, 0]
        }
    }
}
