import AVFoundation

/// 音效：牌碰牌的脆响、摸牌的摩擦、骰子在骰仓里乱跳、自动麻将机洗牌的马达和哗啦声、远处别桌的牌声。
/// 现在全部用物理模型实时合成（衰减共振 + 噪声），不依赖素材；
/// 以后把实录音频放进 App 的 Sounds 文件夹（例如 clack_1.wav … clack_6.wav），会自动优先使用实录。
@MainActor
final class SoundEngine {
    static let shared = SoundEngine()

    enum Effect: String, CaseIterable {
        case clack, tileSlide, dice, machine, pushTiles, pushDown, button
    }

    private let engine = AVAudioEngine()
    private let submix = AVAudioMixerNode()
    private let reverb = AVAudioUnitReverb()
    private var pool: [AVAudioPlayerNode] = []
    private var poolIndex = 0
    private var ambientPlayer = AVAudioPlayerNode()
    private var buffers: [Effect: [AVAudioPCMBuffer]] = [:]
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var speakers: [AVSpeechSynthesizer] = (0..<4).map { _ in AVSpeechSynthesizer() }
    private var started = false

    var effectsVolume: Float = 0.9 { didSet { submix.outputVolume = effectsVolume } }
    var voiceEnabled = true
    var ambientVolume: Float = 0.35 { didSet { ambientPlayer.volume = ambientVolume } }
    var voiceVolume: Float = 0.9
    /// 普通话 zh-CN，广东/港式玩法切到粤语 zh-HK。
    var voiceLanguage = "zh-CN"
    /// 每个座位的嗓音（音高）。
    var seatPitch: [Float] = [1.05, 0.82, 1.28, 0.95]

    // MARK: 启动

    func start() {
        guard !started else { return }
        started = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        engine.attach(submix)
        engine.attach(reverb)
        reverb.loadFactoryPreset(.mediumRoom)
        reverb.wetDryMix = 14
        engine.connect(submix, to: reverb, format: nil)
        engine.connect(reverb, to: engine.mainMixerNode, format: nil)
        for _ in 0..<12 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: submix, format: format)
            pool.append(p)
        }
        engine.attach(ambientPlayer)
        engine.connect(ambientPlayer, to: engine.mainMixerNode, format: format)

        synthesizeAll()
        do { try engine.start() } catch { print("音频启动失败: \(error)") }
        for p in pool { p.play() }
        if let amb = makeAmbient() {
            ambientPlayer.volume = ambientVolume
            ambientPlayer.scheduleBuffer(amb, at: nil, options: .loops)
            ambientPlayer.play()
        }
        applySettings()
    }

    /// 读取设置页的开关。
    func applySettings() {
        let d = UserDefaults.standard
        func flag(_ k: String) -> Bool { d.object(forKey: k) == nil ? true : d.bool(forKey: k) }
        effectsVolume = flag("sfxOn") ? d.float(forKey: "sfxVolume") : 0
        voiceVolume = d.float(forKey: "voiceVolume")
        voiceEnabled = flag("voiceOn")
        ambientVolume = flag("ambientOn") ? d.float(forKey: "ambientVolume") * 0.7 : 0
    }

    // MARK: 播放

    /// seat 决定声像：本家在正前方、下家在右、对家远处、上家在左。
    func play(_ effect: Effect, seat: Int = 0, volume: Float = 1) {
        guard started, let list = buffers[effect], !list.isEmpty else { return }
        let buf = list.randomElement()!
        let p = pool[poolIndex]
        poolIndex = (poolIndex + 1) % pool.count
        p.pan = [0, 0.65, 0, -0.65][seat % 4]
        p.volume = volume * [1.0, 0.8, 0.6, 0.8][seat % 4]
        p.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        if !p.isPlaying { p.play() }
    }

    func speak(_ text: String, seat: Int, urgent: Bool = false) {
        guard voiceEnabled else { return }
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: voiceLanguage) ?? AVSpeechSynthesisVoice(language: "zh-CN")
        u.rate = urgent ? 0.56 : 0.50
        u.pitchMultiplier = seatPitch[seat % 4]
        u.volume = (urgent ? 1.0 : 0.85) * voiceVolume
        let s = speakers[seat % 4]
        if urgent && s.isSpeaking { s.stopSpeaking(at: .immediate) }
        s.speak(u)
    }

    // MARK: 合成

    private func synthesizeAll() {
        for e in Effect.allCases {
            if let recorded = loadRecorded(e), !recorded.isEmpty {
                buffers[e] = recorded
                continue
            }
            switch e {
            case .clack: buffers[e] = (0..<8).map { _ in clack(hardness: Float.random(in: 0.7...1.0)) }
            case .tileSlide: buffers[e] = (0..<4).map { _ in slide() }
            case .dice: buffers[e] = [diceRattle()]
            case .machine: buffers[e] = [machine()]
            case .pushTiles: buffers[e] = [pushTiles()]
            case .pushDown: buffers[e] = (0..<2).map { _ in pushDown() }
            case .button: buffers[e] = [clack(hardness: 0.4, length: 0.05)]
            }
        }
    }

    private func loadRecorded(_ e: Effect) -> [AVAudioPCMBuffer]? {
        var out: [AVAudioPCMBuffer] = []
        for i in 1...8 {
            for ext in ["wav", "caf", "m4a"] {
                guard let url = Bundle.main.url(forResource: "\(e.rawValue)_\(i)", withExtension: ext, subdirectory: "Sounds"),
                      let file = try? AVAudioFile(forReading: url),
                      let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                      (try? file.read(into: buf)) != nil else { continue }
                out.append(buf)
            }
        }
        return out.isEmpty ? nil : out
    }

    private func makeBuffer(seconds: Double, _ fill: (inout [Float]) -> Void) -> AVAudioPCMBuffer {
        let n = Int(seconds * 44100)
        var samples = [Float](repeating: 0, count: n)
        fill(&samples)
        // 防爆音
        let peak = samples.map(abs).max() ?? 1
        let g: Float = peak > 0.95 ? 0.95 / peak : 1
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        buf.frameLength = AVAudioFrameCount(n)
        let ch = buf.floatChannelData![0]
        for i in 0..<n { ch[i] = samples[i] * g }
        return buf
    }

    /// 一次碰撞：若干个衰减的共振频率 + 很短的噪声瞬态。牌是密胺/树脂，声音偏脆偏亮。
    private func addImpact(_ s: inout [Float], at start: Int, gain: Float, hardness: Float, muffled: Bool = false) {
        let sr: Float = 44100
        let modes: [(Float, Float, Float)] = [
            (Float.random(in: 2300...3300), 0.020, 1.0),
            (Float.random(in: 4800...6200), 0.008, 0.55 * hardness),
            (Float.random(in: 950...1350), 0.030, 0.6),
            (Float.random(in: 160...220), 0.035, 0.35),   // 桌面
        ]
        let len = Int(0.09 * sr)
        var lp: Float = 0
        for i in 0..<len where start + i < s.count {
            let t = Float(i) / sr
            var v: Float = 0
            for (f, decay, a) in modes {
                if muffled && f > 2000 { continue }
                v += sin(2 * .pi * f * t + a) * exp(-t / decay) * a
            }
            if i < Int(0.0025 * sr) { v += Float.random(in: -1...1) * hardness * (1 - Float(i) / (0.0025 * sr)) }
            if muffled { lp += (v - lp) * 0.15; v = lp }
            s[start + i] += v * gain * 0.35
        }
    }

    private func clack(hardness: Float, length: Double = 0.12) -> AVAudioPCMBuffer {
        makeBuffer(seconds: length) { s in
            addImpact(&s, at: 0, gain: 1, hardness: hardness)
            // 常见的“二次轻弹”
            if Bool.random() { addImpact(&s, at: Int(Float.random(in: 0.012...0.022) * 44100), gain: 0.25, hardness: hardness) }
        }
    }

    private func noiseBand(_ s: inout [Float], from: Int, to: Int, gain: Float, smooth: Float) {
        var lp: Float = 0, lp2: Float = 0
        for i in max(0, from)..<min(s.count, to) {
            let n = Float.random(in: -1...1)
            lp += (n - lp) * smooth
            lp2 += (lp - lp2) * smooth
            let env = sin(.pi * Float(i - from) / Float(max(1, to - from)))
            s[i] += (lp - lp2) * gain * env
        }
    }

    private func slide() -> AVAudioPCMBuffer {
        makeBuffer(seconds: 0.22) { s in
            noiseBand(&s, from: 0, to: Int(0.17 * 44100), gain: 1.6, smooth: 0.35)
            addImpact(&s, at: Int(0.165 * 44100), gain: 0.45, hardness: 0.6)
        }
    }

    private func diceRattle() -> AVAudioPCMBuffer {
        makeBuffer(seconds: 1.7) { s in
            var t: Float = 0.02
            while t < 1.5 {
                let density = 1 - t / 1.6
                addImpact(&s, at: Int(t * 44100), gain: 0.35 * density + 0.05, hardness: 1.0)
                t += Float.random(in: 0.012...0.07) / max(0.25, density)
            }
            // 塑料骰仓的空腔共鸣
            for i in 0..<Int(1.4 * 44100) {
                let tt = Float(i) / 44100
                s[i] += sin(2 * .pi * 420 * tt) * 0.02 * exp(-tt * 1.5)
            }
        }
    }

    /// 自动麻将机：电机嗡嗡声 + 机器里面的牌哗啦哗啦（闷）。
    private func machine() -> AVAudioPCMBuffer {
        makeBuffer(seconds: 2.4) { s in
            let sr: Float = 44100
            for i in 0..<s.count {
                let t = Float(i) / sr
                let env = min(1, t * 4) * min(1, (2.4 - t) * 3)
                let hum = sin(2 * .pi * 98 * t) * 0.18 + sin(2 * .pi * 196 * t) * 0.07 + sin(2 * .pi * 49 * t) * 0.12
                s[i] += hum * env * 0.6
            }
            var t: Float = 0.1
            while t < 2.2 {
                addImpact(&s, at: Int(t * sr), gain: Float.random(in: 0.15...0.4), hardness: 0.5, muffled: true)
                t += Float.random(in: 0.006...0.03)
            }
            noiseBand(&s, from: Int(0.1 * sr), to: Int(2.2 * sr), gain: 0.4, smooth: 0.08)
        }
    }

    /// 收牌：大家把牌推进机器口。
    private func pushTiles() -> AVAudioPCMBuffer {
        makeBuffer(seconds: 0.9) { s in
            noiseBand(&s, from: 0, to: Int(0.7 * 44100), gain: 1.2, smooth: 0.3)
            var t: Float = 0.02
            while t < 0.75 {
                addImpact(&s, at: Int(t * 44100), gain: Float.random(in: 0.2...0.55), hardness: 0.8)
                t += Float.random(in: 0.01...0.04)
            }
        }
    }

    /// 推倒亮牌：一排牌依次倒在台呢上。
    private func pushDown() -> AVAudioPCMBuffer {
        makeBuffer(seconds: 0.45) { s in
            var t: Float = 0
            for _ in 0..<12 {
                addImpact(&s, at: Int(t * 44100), gain: Float.random(in: 0.35...0.6), hardness: 0.85)
                t += Float.random(in: 0.012...0.022)
            }
        }
    }

    /// 环境声：房间底噪 + 隔壁桌偶尔的牌声（闷、远）。
    private func makeAmbient() -> AVAudioPCMBuffer? {
        makeBuffer(seconds: 12) { s in
            var brown: Float = 0
            for i in 0..<s.count {
                brown = (brown + Float.random(in: -1...1) * 0.02) * 0.995
                s[i] += brown * 0.25
            }
            var t: Float = 0.3
            while t < 11.5 {
                // 一阵连续的出牌/码牌声
                let burst = Int.random(in: 1...4)
                for k in 0..<burst {
                    addImpact(&s, at: Int((t + Float(k) * 0.09) * 44100), gain: Float.random(in: 0.04...0.09), hardness: 0.6, muffled: true)
                }
                t += Float.random(in: 0.6...2.2)
            }
        }
    }
}
