import AVFoundation
import QuartzCore

/// 人声用声音包（见 VoicePack.swift），没有对应录音时才用系统语音。
/// 音效：牌碰牌的脆响、摸牌的摩擦、骰子在骰仓里乱跳、自动麻将机洗牌的马达和哗啦声、远处别桌的牌声。
/// 现在全部用物理模型实时合成（衰减共振 + 噪声），不依赖素材；
/// 以后把实录音频放进 App 的 Sounds 文件夹（例如 clack_1.wav … clack_6.wav），会自动优先使用实录。
@MainActor
final class SoundEngine {
    static let shared = SoundEngine()

    enum Effect: String, CaseIterable, Sendable {
        case clack, tileSlide, dice, machine, pushTiles, pushDown, button, step, cup, chair, pour
    }

    private let engine = AVAudioEngine()
    private let submix = AVAudioMixerNode()
    private let reverb = AVAudioUnitReverb()
    private var pool: [AVAudioPlayerNode] = []
    private var poolIndex = 0
    private var ambientPlayer = AVAudioPlayerNode()
    // 背景音乐：三首轮着放，有人说话时压低
    private let musicPlayer = AVAudioPlayerNode()
    private var musicVolume: Float = 0, musicLevel: Float = 0, musicNow = -1, musicQueued = false
    private var duckUntil: TimeInterval = 0, musicTask: Task<Void, Never>?
    private var buffers: [Effect: [AVAudioPCMBuffer]] = [:]
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var speakers: [AVSpeechSynthesizer] = (0..<4).map { _ in AVSpeechSynthesizer() }
    private var started = false
    private var wantsRunning = false
    /// 人声单独一路：每个座位一个声源，按座位方位摆，比牌声少一点房间混响。
    private let voiceMix = AVAudioMixerNode()
    private let voiceReverb = AVAudioUnitReverb()
    private var mouths: [AVAudioPlayerNode] = []
    private var clips: [String: AVAudioPCMBuffer] = [:]
    /// 每个座位用哪个声音包。
    var packs: [String] = ["meimei", "dashu", "ajie", "xiaoge"]
    /// 联机时别的玩家自己选的嗓子。
    var seatVoices: [String?] = [nil, nil, nil, nil]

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
        configureSession()
        engine.attach(submix); engine.attach(reverb); engine.attach(voiceMix); engine.attach(voiceReverb)
        reverb.loadFactoryPreset(.mediumRoom)
        reverb.wetDryMix = 14
        voiceReverb.loadFactoryPreset(.smallRoom)
        voiceReverb.wetDryMix = 4          // 混响重了字就糊
        engine.connect(submix, to: reverb, format: nil)
        engine.connect(reverb, to: engine.mainMixerNode, format: nil)
        engine.connect(voiceMix, to: voiceReverb, format: nil)
        engine.connect(voiceReverb, to: engine.mainMixerNode, format: nil)
        for _ in 0..<12 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: submix, format: format)
            pool.append(p)
        }
        for s in 0..<4 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: voiceMix, format: format)
            p.pan = [0, 0.55, 0, -0.55][s]
            p.volume = [1.0, 0.95, 0.85, 0.95][s]
            mouths.append(p)
        }
        engine.attach(ambientPlayer)
        engine.connect(ambientPlayer, to: engine.mainMixerNode, format: format)
        engine.attach(musicPlayer)
        engine.connect(musicPlayer, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        applySettings()
        observe()
        // 合成音效要算上百毫秒，放后台做，不卡开场动画
        Task { [weak self] in
            guard let self else { return }
            let made = await Task.detached(priority: .userInitiated) { Synth().all() }.value
            for (e, list) in made { self.buffers[e] = self.loadRecorded(e) ?? list.map(self.pcm) }
            self.ambient = await Task.detached(priority: .utility) { Synth().ambient() }.value
            self.resume()
        }
        resume()
    }
    private var ambient: [Float]?

    private func configureSession() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// 来电话、拔耳机、换蓝牙、切后台以后引擎会停；停着的时候往里放声音会直接崩溃。
    private func observe() {
        let c = NotificationCenter.default
        c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) == .began
            MainActor.assumeIsolated { if !began { self?.resume() } }
        }
        c.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.resume() } }
        c.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.configureSession(); self?.resume() } }
    }

    func pause() {
        wantsRunning = false
        engine.pause()
        for s in speakers where s.isSpeaking { s.stopSpeaking(at: .immediate) }
    }
    func resume() {
        guard started else { return }
        wantsRunning = true
        if !engine.isRunning {
            try? AVAudioSession.sharedInstance().setActive(true)
            do { try engine.start() } catch { print("音频启动失败: \(error)"); return }
        }
        for p in pool + mouths where !p.isPlaying { p.play() }
        if let a = ambient, !ambientPlayer.isPlaying {
            ambientPlayer.stop()
            ambientPlayer.scheduleBuffer(pcm(a), at: nil, options: .loops)
            ambientPlayer.play()
        }
    }
    /// 音量慢慢推上去、压下来；一首放完歇几秒换下一首。手机里正放着别的歌（音乐、播客）就不抢。
    private func runMusic() {
        guard musicTask == nil, musicVolume > 0 else { return }
        musicTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let quiet = AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint
                let goal = quiet || !self.wantsRunning ? 0 : self.musicVolume * (CACurrentMediaTime() < self.duckUntil ? 0.4 : 1)
                self.musicLevel += (goal - self.musicLevel) * (goal < self.musicLevel ? 0.45 : 0.10)
                if abs(goal - self.musicLevel) < 0.002 { self.musicLevel = goal }
                self.musicPlayer.volume = self.musicLevel
                if self.musicVolume == 0, self.musicLevel == 0 { self.musicPlayer.stop(); self.musicQueued = false; self.musicTask = nil; return }
                if self.engine.isRunning, self.wantsRunning {
                    if !self.musicQueued, !quiet { self.nextTrack() } else if self.musicQueued, !self.musicPlayer.isPlaying { self.musicPlayer.play() }
                }
                try? await Task.sleep(for: .milliseconds(self.musicLevel == goal ? 250 : 80))
            }
        }
    }
    private func nextTrack() {
        let songs = (1...8).compactMap { Bundle.main.url(forResource: "bgm_\($0)", withExtension: "m4a", subdirectory: "Music") }
        guard !songs.isEmpty else { return }
        musicNow = musicNow < 0 ? .random(in: 0..<songs.count) : (musicNow + 1) % songs.count
        guard let f = try? AVAudioFile(forReading: songs[musicNow]) else { return }
        musicQueued = true
        musicPlayer.scheduleFile(f, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in try? await Task.sleep(for: .seconds(4)); self?.musicQueued = false }
        }
        musicPlayer.play()
        debugLog("MJ 音乐 \(songs[musicNow].lastPathComponent) 音量 \(musicVolume)")
    }
    /// 引擎停了就先试着拉起来；拉不起来这一声就不放。
    private func ready() -> Bool {
        guard started, wantsRunning else { return false }
        if !engine.isRunning { resume() }
        return engine.isRunning
    }

    /// 读取设置页的开关。
    func applySettings() {
        let d = UserDefaults.standard
        func flag(_ k: String) -> Bool { d.object(forKey: k) == nil ? true : d.bool(forKey: k) }
        effectsVolume = flag("sfxOn") ? d.float(forKey: "sfxVolume") : 0
        voiceVolume = d.float(forKey: "voiceVolume")
        voiceEnabled = flag("voiceOn")
        voiceMix.outputVolume = voiceEnabled ? voiceVolume : 0
        let new = VoicePack.choice()
        if new != packs { packs = new; clips = [:] }
        musicVolume = flag("musicOn") ? d.float(forKey: "musicVolume") * 0.55 : 0
        runMusic()
        ambientVolume = flag("ambientOn") ? d.float(forKey: "ambientVolume") * 0.7 : 0
    }

    // MARK: 播放

    /// seat 决定声像：本家在正前方、下家在右、对家远处、上家在左。
    func play(_ effect: Effect, seat: Int = 0, volume: Float = 1) {
        guard ready(), effectsVolume > 0, let list = buffers[effect], !list.isEmpty else { return }
        let buf = list.randomElement()!
        let p = pool[poolIndex]
        poolIndex = (poolIndex + 1) % pool.count
        p.pan = [0, 0.65, 0, -0.65][seat % 4]
        p.volume = volume * [1.0, 0.8, 0.6, 0.8][seat % 4]
        p.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        if !p.isPlaying { p.play() }
    }

    /// 说一句。返回说多久（秒），嘴型跟着动。
    @discardableResult
    func say(_ key: String, seat: Int, urgent: Bool = false) -> Double {
        guard voiceEnabled, let line = VoiceLine.table[key] else { return 0 }
        let theirs = seatVoices[seat % 4].flatMap { v in VoicePack.builtIn.contains { $0.id == v } ? v : nil }
        var pack = VoicePack.resolve(theirs ?? packs[seat % 4], cantonese: voiceLanguage == "zh-HK")
        if let p = pack, p.id == "mine", p.url(key) == nil { pack = VoicePack.resolve(VoicePack.defaults[seat % 4], cantonese: voiceLanguage == "zh-HK") }
        if let pack, let clip = clip(key, pack), ready() {
            let m = mouths[seat % 4]
            if urgent || m.isPlaying { m.stop() }
            m.scheduleBuffer(clip, at: nil, options: .interrupts, completionHandler: nil)
            m.play()
            let long = Double(clip.frameLength) / clip.format.sampleRate
            duckUntil = max(duckUntil, CACurrentMediaTime() + long + 0.25)
            return long
        }
        let text = voiceLanguage == "zh-HK" ? line.yue : line.zh
        speak(text, seat: seat, urgent: urgent)
        return 0.25 + 0.2 * Double(text.count)
    }

    private func clip(_ key: String, _ pack: VoicePack) -> AVAudioPCMBuffer? {
        let id = pack.id + "/" + key
        if let c = clips[id] { return c }
        guard let u = pack.url(key), let f = try? AVAudioFile(forReading: u), f.length > 0,
              let raw = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: raw)) != nil else { return nil }
        let out: AVAudioPCMBuffer
        if f.processingFormat.sampleRate == format.sampleRate, f.processingFormat.channelCount == 1 { out = raw } else {
            guard let conv = AVAudioConverter(from: f.processingFormat, to: format),
                  let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(raw.frameLength) * format.sampleRate / f.processingFormat.sampleRate) + 64) else { return nil }
            var fed = false
            conv.convert(to: b, error: nil) { _, st in
                if fed { st.pointee = .endOfStream; return nil }
                fed = true; st.pointee = .haveData; return raw
            }
            out = b
        }
        clips[id] = out
        return out
    }

    private func speak(_ text: String, seat: Int, urgent: Bool = false) {
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: voiceLanguage) ?? AVSpeechSynthesisVoice(language: "zh-CN")
        u.rate = urgent ? 0.56 : 0.50
        u.pitchMultiplier = seatPitch[seat % 4]
        u.volume = (urgent ? 1.0 : 0.85) * voiceVolume
        let s = speakers[seat % 4]
        if urgent && s.isSpeaking { s.stopSpeaking(at: .immediate) }
        s.speak(u)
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

    private func pcm(_ samples: [Float]) -> AVAudioPCMBuffer {
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buf.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        return buf
    }
}

/// 纯计算的音效合成，不碰音频引擎，可以在后台跑。
private struct Synth: Sendable {
    func all() -> [SoundEngine.Effect: [[Float]]] {
        [.clack: (0..<8).map { _ in clack(hardness: Float.random(in: 0.7...1.0)) }, .tileSlide: (0..<4).map { _ in slide() }, .dice: [diceRattle()],
         .machine: [machine()], .pushTiles: [pushTiles()], .pushDown: (0..<2).map { _ in pushDown() }, .button: [clack(hardness: 0.4, length: 0.05)],
         .step: (0..<5).map { _ in step() }, .cup: (0..<3).map { _ in cup() }, .chair: (0..<2).map { _ in chair() }, .pour: [pour()]]
    }

    private func makeBuffer(seconds: Double, _ fill: (inout [Float]) -> Void) -> [Float] {
        let n = Int(seconds * 44100)
        var samples = [Float](repeating: 0, count: n)
        fill(&samples)
        // 防爆音
        let peak = samples.map(abs).max() ?? 1
        let g: Float = peak > 0.95 ? 0.95 / peak : 1
        return g == 1 ? samples : samples.map { $0 * g }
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

    private func clack(hardness: Float, length: Double = 0.12) -> [Float] {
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

    private func slide() -> [Float] {
        makeBuffer(seconds: 0.22) { s in
            noiseBand(&s, from: 0, to: Int(0.17 * 44100), gain: 1.6, smooth: 0.35)
            addImpact(&s, at: Int(0.165 * 44100), gain: 0.45, hardness: 0.6)
        }
    }

    /// 鞋底踩在瓷砖上：闷的一下，带一点沙沙声。
    private func step() -> [Float] {
        makeBuffer(seconds: 0.16) { s in
            let f = Float.random(in: 78...108), g = Float.random(in: 0.8...1)
            for i in 0..<s.count { let t = Float(i) / 44100; s[i] += sin(2 * .pi * f * t) * exp(-t / 0.022) * 0.42 * g }
            noiseBand(&s, from: 0, to: 1900, gain: 0.75 * g, smooth: 0.22)
            noiseBand(&s, from: 2600, to: 5600, gain: 0.30 * g, smooth: 0.30)
        }
    }
    /// 小瓷杯搁到石桌上。
    private func cup() -> [Float] {
        makeBuffer(seconds: 0.28) { s in
            let k = Float.random(in: 0.94...1.07)
            for i in 0..<s.count {
                let t = Float(i) / 44100
                s[i] = (sin(2 * .pi * 2650 * k * t) * exp(-t / 0.040) * 0.30 + sin(2 * .pi * 4310 * k * t) * exp(-t / 0.026) * 0.20 + sin(2 * .pi * 6900 * k * t) * exp(-t / 0.012) * 0.12 + sin(2 * .pi * 310 * t) * exp(-t / 0.018) * 0.22)
            }
        }
    }
    /// 椅子腿蹭地。
    private func chair() -> [Float] {
        makeBuffer(seconds: 0.55) { s in
            noiseBand(&s, from: 0, to: Int(0.46 * 44100), gain: 0.9, smooth: 0.10)
            let f = Float.random(in: 150...190)
            for i in 0..<Int(0.44 * 44100) { let t = Float(i) / 44100; s[i] += (sin(2 * .pi * f * t) > 0.55 ? 1 : 0) * 0.07 * sin(.pi * t / 0.44) }
        }
    }
    private func pour() -> [Float] {
        makeBuffer(seconds: 1.3) { s in
            noiseBand(&s, from: 0, to: Int(1.25 * 44100), gain: 0.35, smooth: 0.42)
            var t: Float = 0.05
            while t < 1.15 {                                        // 水泡的咕噜声
                let f = Float.random(in: 480...1150), a = Int(t * 44100)
                for i in 0..<1400 where a + i < s.count { let x = Float(i) / 44100; s[a + i] += sin(2 * .pi * f * (1 + 6 * x) * x) * exp(-x / 0.009) * 0.10 }
                t += Float.random(in: 0.02...0.06)
            }
        }
    }

    private func diceRattle() -> [Float] {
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
    private func machine() -> [Float] {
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
    private func pushTiles() -> [Float] {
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
    private func pushDown() -> [Float] {
        makeBuffer(seconds: 0.45) { s in
            var t: Float = 0
            for _ in 0..<12 {
                addImpact(&s, at: Int(t * 44100), gain: Float.random(in: 0.35...0.6), hardness: 0.85)
                t += Float.random(in: 0.012...0.022)
            }
        }
    }

    /// 环境声：房间底噪 + 隔壁桌偶尔的牌声（闷、远）。
    func ambient() -> [Float] {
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
