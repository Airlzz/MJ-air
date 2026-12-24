import Foundation

/// 一个表情：脸上各处的 ARKit 形变，加一点头和身子的动作。
struct Emote: Identifiable {
    let id, name, icon: String
    /// 没有整套形变的老人物：笑（正）、苦（负），张嘴多少。
    let mood: Float
    var open: Float = 0
    let w: [String: Float]
    var nod: Float = 0          // 仰头为正
    var tilt: Float = 0
    var lean: Float = 0         // 往前凑为正
    var shake: Float = 0        // 摇头、发抖、笑得一颤一颤
    var beat: Float = 0         // shake 每秒几下
    var pair: Bool = true

    /// 左右对称的写一次。
    private static func both(_ d: [String: Float]) -> [String: Float] {
        var r: [String: Float] = [:]
        for (k, v) in d { if k.hasSuffix("*") { let n = String(k.dropLast()); r[n + "Left"] = v; r[n + "Right"] = v } else { r[k] = v } }
        return r
    }
    static let all: [Emote] = [
        Emote(id: "laugh", name: "大笑", icon: "😆", mood: 1, open: 0.8, w: both(["mouthSmile*": 1, "jawOpen": 0.55, "eyeSquint*": 0.9, "cheekSquint*": 0.9, "browOuterUp*": 0.35, "mouthUpperUp*": 0.3]), nod: 0.14, lean: -0.12, shake: 0.05, beat: 5),
        Emote(id: "smile", name: "微笑", icon: "🙂", mood: 0.7, w: both(["mouthSmile*": 0.8, "eyeSquint*": 0.4, "cheekSquint*": 0.4, "browInnerUp": 0.12])),
        Emote(id: "smirk", name: "得意", icon: "😏", mood: 0.6, w: ["mouthSmileLeft": 0.85, "mouthSmileRight": 0.12, "mouthLeft": 0.25, "browOuterUpLeft": 0.75, "browDownRight": 0.35, "eyeSquintLeft": 0.35, "eyeSquintRight": 0.55], nod: 0.08, tilt: 0.12, lean: -0.08),
        Emote(id: "wink", name: "眨眼", icon: "😉", mood: 0.8, w: ["eyeBlinkLeft": 1, "cheekSquintLeft": 0.8, "mouthSmileLeft": 0.9, "mouthSmileRight": 0.45, "browOuterUpRight": 0.4], tilt: 0.13),
        Emote(id: "kiss", name: "亲亲", icon: "😘", mood: 0.4, w: both(["mouthPucker": 0.8, "mouthFunnel": 0.3, "eyeBlink*": 0.55, "browInnerUp": 0.35]), nod: 0.03, tilt: 0.07, lean: 0.12),
        Emote(id: "tongue", name: "调皮", icon: "😜", mood: 0.9, open: 0.5, w: ["eyeBlinkRight": 1, "eyeWideLeft": 0.8, "jawOpen": 0.4, "mouthSmileLeft": 1, "mouthSmileRight": 1, "cheekSquintRight": 0.8, "browOuterUpLeft": 0.9], tilt: -0.16, lean: 0.06),
        Emote(id: "shock", name: "震惊", icon: "😱", mood: -0.2, open: 1, w: both(["jawOpen": 0.8, "eyeWide*": 1, "browInnerUp": 0.9, "browOuterUp*": 0.9, "mouthFunnel": 0.35]), nod: 0.05, lean: -0.2),
        Emote(id: "doubt", name: "怀疑", icon: "🤨", mood: -0.2, w: ["browOuterUpRight": 1, "browInnerUp": 0.25, "browDownLeft": 0.8, "eyeSquintLeft": 0.7, "mouthPressLeft": 0.5, "mouthRight": 0.35, "mouthFrownLeft": 0.3], tilt: 0.12, lean: 0.10),
        Emote(id: "angry", name: "生气", icon: "😡", mood: -0.8, w: both(["browDown*": 1, "eyeSquint*": 0.8, "noseSneer*": 1, "mouthPress*": 0.5, "mouthFrown*": 0.9, "jawForward": 0.4]), nod: -0.10, lean: 0.14),
        Emote(id: "grit", name: "咬牙", icon: "😬", mood: -0.6, w: both(["mouthStretch*": 0.9, "mouthUpperUp*": 0.55, "browDown*": 0.55, "eyeSquint*": 0.6, "noseSneer*": 0.3]), shake: 0.012, beat: 11),
        Emote(id: "cry", name: "大哭", icon: "😭", mood: -1, open: 0.7, w: both(["browInnerUp": 1, "mouthFrown*": 0.9, "jawOpen": 0.45, "eyeBlink*": 0.75, "cheekSquint*": 0.7, "mouthStretch*": 0.45]), nod: -0.12, lean: 0.10, shake: 0.03, beat: 6),
        Emote(id: "pity", name: "委屈", icon: "🥺", mood: -0.7, w: both(["browInnerUp": 1, "mouthFrown*": 0.55, "mouthShrugUpper": 0.45, "mouthPucker": 0.25, "eyeWide*": 0.35]), nod: -0.13, tilt: 0.08),
        Emote(id: "blank", name: "无语", icon: "😑", mood: -0.2, w: both(["eyeBlink*": 0.5, "mouthPress*": 0.8, "mouthStretch*": 0.7, "browInnerUp": 0.05]), nod: 0.02),
        Emote(id: "scorn", name: "嫌弃", icon: "😒", mood: -0.5, w: ["noseSneerLeft": 0.9, "noseSneerRight": 0.4, "mouthUpperUpLeft": 0.55, "eyeSquintLeft": 0.6, "eyeSquintRight": 0.5, "browDownLeft": 0.5, "browOuterUpRight": 0.35, "mouthFrownRight": 0.6], nod: 0.09, tilt: -0.08, lean: -0.14),
        Emote(id: "puff", name: "鼓腮", icon: "😤", mood: -0.4, w: both(["cheekPuff": 1, "browDown*": 1, "mouthPucker": 0.25, "eyeSquint*": 0.2]), nod: -0.05),
        Emote(id: "sleepy", name: "犯困", icon: "🥱", mood: 0, open: 1, w: both(["jawOpen": 0.75, "eyeBlink*": 0.85, "browInnerUp": 0.55, "mouthFunnel": 0.25]), nod: 0.12, lean: -0.12),
        Emote(id: "no", name: "不行", icon: "🙅", mood: -0.4, w: both(["browDown*": 0.4, "mouthPress*": 0.6, "mouthFrown*": 0.4, "eyeBlink*": 0.35]), shake: 0.22, beat: 2.2),
        Emote(id: "hmm", name: "盘算", icon: "🤔", mood: 0, w: ["mouthLeft": 1, "mouthPucker": 0.6, "browDownLeft": 0.45, "browOuterUpRight": 0.6, "eyeSquintLeft": 0.5, "eyeSquintRight": 0.35], tilt: 0.10, lean: 0.06),
    ]
    static func find(_ id: String) -> Emote? { all.first { $0.id == id } }
    /// 适合平时一直挂在脸上的。
    static let resting = ["smile", "smirk", "blank", "scorn", "doubt", "angry", "pity", "puff"].compactMap(find)
}
