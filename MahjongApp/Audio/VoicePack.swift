import AVFoundation

/// 一句台词：编号、普通话、粤语。报牌的编号是 t + 牌的序号。
struct VoiceLine: Decodable {
    let k, zh, yue: String
    static let all: [VoiceLine] = {
        guard let u = Bundle.main.url(forResource: "lines", withExtension: "json", subdirectory: "Voice"), let d = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([VoiceLine].self, from: d)) ?? []
    }()
    static let table = Dictionary(uniqueKeysWithValues: all.map { ($0.k, $0) })
}

/// 声音包：App 自带的在 Voice/<id>/，自己录的在“文稿/voice/mine/”。
struct VoicePack: Identifiable, Equatable {
    let id, name, note: String
    var cantonese = false

    static let builtIn: [VoicePack] = [
        VoicePack(id: "dashu", name: "沉稳大叔", note: "低沉，不紧不慢"),
        VoicePack(id: "shifu", name: "老师傅", note: "嗓子厚，有年纪"),
        VoicePack(id: "xiaoge", name: "豪爽小哥", note: "亮，语速快"),
        VoicePack(id: "cixing", name: "磁性男声", note: "温和，清楚"),
        VoicePack(id: "ajie", name: "爽利阿姐", note: "利落，干脆"),
        VoicePack(id: "wenrou", name: "温柔女声", note: "柔和，舒缓"),
        VoicePack(id: "meimei", name: "活泼妹妹", note: "高，甜"),
        VoicePack(id: "yue_f", name: "粤语女声", note: "广东、港式玩法用", cantonese: true),
        VoicePack(id: "yue_m", name: "粤语男声", note: "广东、港式玩法用", cantonese: true),
    ].filter { Bundle.main.url(forResource: "t0", withExtension: "m4a", subdirectory: "Voice/" + $0.id) != nil }
    static let mine = VoicePack(id: "mine", name: "我的录音", note: "自己录的")
    static let system = VoicePack(id: "system", name: "系统语音", note: "手机自带")

    static let mineFolder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("voice/mine", isDirectory: true)
    static var recorded: Set<String> {
        Set(((try? FileManager.default.contentsOfDirectory(atPath: mineFolder.path)) ?? []).filter { $0.hasSuffix(".m4a") }.map { String($0.dropLast(4)) })
    }

    func url(_ key: String) -> URL? {
        if id == "mine" { let u = Self.mineFolder.appendingPathComponent(key + ".m4a"); return FileManager.default.fileExists(atPath: u.path) ? u : nil }
        return Bundle.main.url(forResource: key, withExtension: "m4a", subdirectory: "Voice/" + id)
    }

    static let defaults = ["meimei", "dashu", "ajie", "xiaoge"]
    static func choice() -> [String] { (0..<4).map { UserDefaults.standard.string(forKey: "voice\($0)") ?? defaults[$0] } }

    /// 说粤语时，普通话嗓子换成同性别的粤语嗓子；自己录的照用。
    static func resolve(_ id: String, cantonese: Bool) -> VoicePack? {
        if id == "system" { return nil }
        if id == "mine" { return mine }
        guard let p = builtIn.first(where: { $0.id == id }) else { return nil }
        if cantonese && !p.cantonese {
            let male = ["dashu", "shifu", "xiaoge", "cixing"].contains(id)
            return builtIn.first { $0.id == (male ? "yue_m" : "yue_f") } ?? builtIn.first { $0.cantonese }
        }
        if !cantonese && p.cantonese { return builtIn.first { $0.id == (id == "yue_m" ? "dashu" : "ajie") } }
        return p
    }
}
