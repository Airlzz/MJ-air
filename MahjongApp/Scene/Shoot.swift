import RealityKit
import Foundation

#if targetEnvironment(simulator)
/// 调试（只在模拟器里有）：MJ_SHOOT=文件，往文件里写指令就能实时挪镜头、贴脸拍人物、让他们做表情。
@MainActor enum Shoot {
    static var cam: (Transform, Float)?
    static var last = "", n = 0, gaze = false, face: (Int, Float, Float, Float)?
    static func tick(_ s: TableScene) {
        n += 1
        if let f = face, f.0 < s.characters.count {
            let m = s.characters[f.0].mouthPoint, q = TableScene.seatRotation(f.0).act([0, 0, -1])
            cam = (TableScene.look(from: m + q * f.1 + [0, 0.10, 0], at: m + [0, f.3, 0]), f.2)
        }
        guard n % 6 == 0, let f = ProcessInfo.processInfo.environment["MJ_SHOOT"], let t = try? String(contentsOfFile: f, encoding: .utf8), t != last else { return }
        last = t
        for l in t.split(separator: "\n") {
            let w = l.split(separator: " ").map(String.init)
            if w[0] == "cam", w.count == 8 { let v = w.dropFirst().compactMap(Float.init); cam = (TableScene.look(from: [v[0], v[1], v[2]], at: [v[3], v[4], v[5]]), v[6]) }
            if w[0] == "cam" { face = nil }
            if w[0] == "face" { face = (Int(w[1])!, Float(w[2])!, Float(w[3])!, Float(w[4])!) }
            if w[0] == "off" { off(s, "on"); for n in w.dropFirst() { off(s, n) } }
            if w[0] == "gaze" { gaze = w[1] == "1" }
            if w[0] == "nocam" { cam = nil }
            if w[0] == "emote", let i = Int(w[1]), i < s.characters.count, let e = Emote.find(w[2]) { s.characters[i].play(e, seconds: 60) }
            if w[0] == "me", s.humanSeat < s.characters.count { s.characters[s.humanSeat].setFirstPerson(w[1] == "0") }
        }
    }

    /// 关掉一样东西，外面用功耗计量它占多少。off 倒影 / off 人物 …；on = 全部恢复。
    static var frozen = false
    static var undo: [() -> Void] = []
    static func off(_ s: TableScene, _ n: String) {
        guard let v = s.view else { return }
        func each(_ e: Entity, _ f: (Entity) -> Void) { f(e); for c in e.children { each(c, f) } }
        func hide(_ test: (Entity) -> Bool) { each(s.root) { e in if e.isEnabled, test(e) { e.isEnabled = false; undo.append { e.isEnabled = true } } } }
        switch n {
        case "倒影": hide { $0.scale.y < 0 }
        case "人物": hide { e in s.characters.contains { $0.body === e } }
        case "静止": let c = s.characters; for x in c { x.body.isEnabled = true }; frozen = true; undo.append { frozen = false }
        case "表情": RealCharacter.noFace = true; undo.append { RealCharacter.noFace = false }
        case "牌": hide { $0.name.hasPrefix("tile-") }
        case "房间": hide { $0.name == RoomBuilder.shellName }
        case "射灯": hide { $0.components.has(SpotLightComponent.self) }
        case "影子": each(s.root) { e in if let c = e.components[SpotLightComponent.Shadow.self] { e.components.remove(SpotLightComponent.Shadow.self); undo.append { e.components.set(c) } } }
        case "落影": each(s.root) { e in if let c = e.components[GroundingShadowComponent.self] { e.components.remove(GroundingShadowComponent.self); undo.append { e.components.set(c) } } }
        case "抗锯齿": v.msaa(false); undo.append { v.msaa(true) }
        case "满帧": v.wake(); let f = v.lively; v.lively = { true }; undo.append { v.lively = f }
        case "全景": hide { $0 === s.root }
        case let x where x.hasPrefix("宽"): let g = v.graphics; v.graphics.width = Int(x.dropFirst()) ?? 0; v.apply(); undo.append { v.graphics = g; v.apply() }
        case let x where x.hasPrefix("帧"): let g = v.graphics; v.graphics.fps = Int(x.dropFirst()) ?? 60; v.apply(); undo.append { v.graphics = g; v.apply() }
        default: undo.forEach { $0() }; undo = []
        }
    }
}
#endif
