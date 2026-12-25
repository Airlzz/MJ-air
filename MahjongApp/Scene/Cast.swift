import Foundation

/// 能坐上牌桌的人。
struct Persona: Identifiable, Equatable {
    let id: String              // 联机和存档里用的编号，不能改
    let name, note: String
    let woman: Bool
    let voice: String
    /// 模型文件；不写就跟编号一样。最早四位换过真人模型，编号留着，旧存档和旧版本的朋友照样认得。
    var model: String? = nil
    var file: String { "p_" + (model ?? id) }

    static let all: [Persona] = [
        Persona(id: "seat0_pink", name: "桃子", note: "粉头发，手气旺", woman: true, voice: "meimei", model: "taozi"),
        Persona(id: "seat1_suit", name: "王叔", note: "打牌也穿西装", woman: false, voice: "dashu", model: "wangshu"),
        Persona(id: "seat2_yuki", name: "李姐", note: "输赢都笑，算账最快", woman: true, voice: "ajie", model: "lijie"),
        Persona(id: "seat3_qiang", name: "阿强", note: "输了怪风水", woman: false, voice: "xiaoge", model: "aqiang"),
        Persona(id: "f03", name: "小紫", note: "只留紫色的牌", woman: true, voice: "wenrou"),
        Persona(id: "f12", name: "丸子", note: "逃课来的", woman: true, voice: "meimei"),
        Persona(id: "f05", name: "粉姐", note: "人美，下手狠", woman: true, voice: "ajie"),
        Persona(id: "f08", name: "阿月", note: "一杯奶茶打到天亮", woman: true, voice: "wenrou"),
        Persona(id: "f17", name: "小青", note: "第一次来，把把胡", woman: true, voice: "meimei"),
        Persona(id: "f11", name: "方姐", note: "什么都看见了，不说", woman: true, voice: "ajie"),
        Persona(id: "party", name: "露露", note: "打完还有下一场", woman: true, voice: "ajie"),
        Persona(id: "boss_f", name: "周总", note: "这局算你有潜力", woman: true, voice: "wenrou"),
        Persona(id: "teacher", name: "赵老师", note: "牌要坐直了打", woman: true, voice: "ajie"),
        Persona(id: "chef", name: "陈大厨", note: "锅里还炖着汤", woman: true, voice: "ajie"),
        Persona(id: "nurse", name: "小唐", note: "专治各种不服", woman: true, voice: "wenrou"),
        Persona(id: "m09", name: "阿杰", note: "头发是输长的", woman: false, voice: "cixing"),
        Persona(id: "m10", name: "阿龙", note: "出牌带风", woman: false, voice: "xiaoge"),
        Persona(id: "m03", name: "老教授", note: "在算概率，别催", woman: false, voice: "shifu"),
        Persona(id: "m05", name: "老顾", note: "钓鱼没钓着，来打牌", woman: false, voice: "shifu"),
        Persona(id: "m04", name: "阿飞", note: "头发里藏了张红中", woman: false, voice: "xiaoge"),
        Persona(id: "m13", name: "老姜", note: "姜还是老的辣", woman: false, voice: "dashu"),
        Persona(id: "m14", name: "老孟", note: "从不点炮，除了刚才", woman: false, voice: "dashu"),
        Persona(id: "sales", name: "小严", note: "这张牌了解一下", woman: false, voice: "cixing"),
        Persona(id: "fatboss", name: "吴总", note: "项目黄了，牌不能黄", woman: false, voice: "dashu"),
        Persona(id: "foreman", name: "老李", note: "砌墙是专业的", woman: false, voice: "shifu"),
        Persona(id: "beardy", name: "铁柱", note: "看着凶，胡了会哭", woman: false, voice: "xiaoge"),
        Persona(id: "doctor", name: "孙大夫", note: "少熬夜，再来一圈", woman: false, voice: "cixing"),
        Persona(id: "pilot", name: "周机长", note: "请系好安全带", woman: false, voice: "dashu"),
    ].filter { url($0.file, "usdz") != nil }
    static func find(_ id: String) -> Persona? { all.first { $0.id == id } }
    static func url(_ name: String, _ ext: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Characters") ?? Bundle.main.url(forResource: name, withExtension: ext)
    }
}

/// 捏脸的滑杆，-1…1。顺序也是联机时发给朋友的顺序，只能往后加。
enum FaceShape: Int, CaseIterable, Identifiable {
    case face, jaw, chin, eye, eyeGap, brow, nose, noseHigh, mouth, lips, cheek
    var id: Int { rawValue }
    var key: String { ["shapeFace", "shapeJaw", "shapeChin", "shapeEye", "shapeEyeGap", "shapeBrow", "shapeNose", "shapeNoseHigh", "shapeMouth", "shapeLips", "shapeCheek"][rawValue] }
    var name: String { ["脸宽", "下颌", "下巴", "眼睛", "眼距", "眉毛", "鼻头", "鼻梁", "嘴宽", "嘴唇", "脸颊"][rawValue] }
    var ends: (String, String) { [("窄", "宽"), ("尖", "方"), ("短", "长"), ("小", "大"), ("近", "远"), ("低", "高"), ("小", "大"), ("平", "挺"), ("窄", "宽"), ("薄", "厚"), ("瘦", "圆")][rawValue] }
}

/// 一个座位上的人长什么样。
struct Guise: Codable, Equatable {
    var who: String
    var shape: [Float] = Array(repeating: 0, count: FaceShape.allCases.count)
    var rest: String?                       // 平时挂在脸上的表情
    var selfie = false                      // 用自己的脸（只有本家）
    var persona: Persona { Persona.find(who) ?? Persona.all[0] }

    /// 联机时发给同桌：人物和捏脸，一共不到 24 个字。自拍的脸不发。
    var wire: String {
        "L:\(who):" + shape.map { v in String(UnicodeScalar(UInt8(97 + Int(((max(-1, min(1, v)) + 1) * 12).rounded())))) }.joined()
    }
    init(who: String) { self.who = who }
    init?(wire: String) {
        let p = wire.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 3, p[0] == "L", Persona.find(p[1]) != nil else { return nil }
        who = p[1]
        for (i, c) in p[2].utf8.prefix(shape.count).enumerated() where (97...121).contains(c) { shape[i] = Float(Int(c) - 97) / 12 - 1 }
    }
}

/// 四个座位现在是谁。0 是“我”。
enum Cast {
    static let defaults = ["seat0_pink", "seat1_suit", "seat2_yuki", "seat3_qiang"]
    static func look(_ seat: Int) -> Guise {
        #if targetEnvironment(simulator)
        if let e = ProcessInfo.processInfo.environment["MJ_CAST"]?.split(separator: ","), seat < e.count { return Guise(who: String(e[seat])) }     // 调试：f03,m09,…
        #endif
        guard let d = UserDefaults.standard.data(forKey: "look\(seat)"), var l = try? JSONDecoder().decode(Guise.self, from: d), Persona.find(l.who) != nil else { return Guise(who: defaults[seat]) }
        let n = FaceShape.allCases.count
        l.shape = Array((l.shape + Array(repeating: 0, count: n)).prefix(n))
        return l
    }
    static func save(_ l: Guise, seat: Int) {
        let old = look(seat).persona
        UserDefaults.standard.set(try? JSONEncoder().encode(l), forKey: "look\(seat)")
        guard l.persona != old else { return }
        // 换了人，嗓子跟着换；玩家自己挑过的声音不动
        let v = UserDefaults.standard.string(forKey: "voice\(seat)")
        if v == nil || v == old.voice || v == VoicePack.defaults[seat] { UserDefaults.standard.set(l.persona.voice, forKey: "voice\(seat)") }
    }
    static func name(_ seat: Int) -> String { seat == 0 ? Pref.nickname : look(seat).persona.name }
}
