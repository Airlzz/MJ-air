import SwiftUI
import AVFoundation

/// 给四个座位各选一个声音包，点一下就试听。
struct VoicePicker: View {
    var onRecord: () -> Void
    var onChange: () -> Void
    @State private var picks = VoicePack.choice()
    private let who = ["我"] + (1..<4).map(Cast.name)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("声音包").font(.system(size: 16, weight: .heavy))
                    Text("选了会先念一句。打广东、港式时自动换成粤语嗓子").font(.system(size: 12)).foregroundStyle(Flat.sub)
                }
                Spacer()
                Button(action: onRecord) { Label("自己录", systemImage: "mic.fill").font(.system(size: 14, weight: .bold)).padding(.horizontal, 14).frame(height: 38) }
                    .buttonStyle(FlatButtonStyle(fill: Flat.red, fg: .white, radius: 19))
            }
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { s in
                    Menu {
                        ForEach(VoicePack.builtIn) { p in Button("\(p.name)（\(p.note)）") { pick(s, p.id) } }
                        if !VoicePack.recorded.isEmpty { Button("我的录音（\(VoicePack.recorded.count) 句）") { pick(s, "mine") } }
                        Button("系统语音") { pick(s, "system") }
                    } label: {
                        VStack(spacing: 2) {
                            Text(who[s]).font(.system(size: 12, weight: .semibold)).foregroundStyle(Flat.sub)
                            HStack(spacing: 3) {
                                Text(name(picks[s])).font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold))
                            }
                        }
                        .foregroundStyle(Flat.ink)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Flat.ink.opacity(0.06)))
                    }
                    .accessibilityLabel("\(who[s])的声音，现在是\(name(picks[s]))")
                }
            }
        }
    }
    private func name(_ id: String) -> String { id == "mine" ? "我的录音" : id == "system" ? "系统语音" : VoicePack.builtIn.first { $0.id == id }?.name ?? "系统语音" }
    private func pick(_ s: Int, _ id: String) {
        picks[s] = id
        UserDefaults.standard.set(id, forKey: "voice\(s)")
        onChange()
        let cantonese = VoicePack.builtIn.first { $0.id == id }?.cantonese ?? false, keep = SoundEngine.shared.voiceLanguage
        SoundEngine.shared.voiceLanguage = cantonese ? "zh-HK" : "zh-CN"
        SoundEngine.shared.say(["c_win2", "c_good1", "c_hurry1", "zimo"][s], seat: s, urgent: true)
        SoundEngine.shared.voiceLanguage = keep
    }
}

/// 录自己的声音包：一句一句念，录完自动剪掉头尾空白、调匀音量。没录的句子用默认嗓子补。
@MainActor
@Observable
final class VoiceRecorder: NSObject {
    var index = 0
    var recording = false
    var denied = false
    var done = VoicePack.recorded
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var temp: URL { FileManager.default.temporaryDirectory.appendingPathComponent("take.wav") }
    var line: VoiceLine { VoiceLine.all[index] }

    func begin() async {
        guard await AVAudioApplication.requestRecordPermission() else { denied = true; return }
        denied = false
        SoundEngine.shared.pause()
        try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, options: [.defaultToSpeaker, .allowBluetooth])
        try? AVAudioSession.sharedInstance().setActive(true)
        let set: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16]
        recorder = try? AVAudioRecorder(url: temp, settings: set)
        recording = recorder?.record(forDuration: 6) ?? false
    }
    func finish() {
        guard recording else { return }
        recorder?.stop()
        recording = false
        if save() { done = VoicePack.recorded; listen() }
    }
    /// 剪空白、统一音量，存成 m4a。
    private func save() -> Bool {
        guard let f = try? AVAudioFile(forReading: temp), f.length > 4000, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil, let x = b.floatChannelData?[0] else { return false }
        let n = Int(b.frameLength), w = 441
        var env: [Float] = []
        for i in stride(from: 0, to: n - w, by: w) { var s: Float = 0; for k in 0..<w { s += abs(x[i + k]) }; env.append(s / Float(w)) }
        guard let top = env.max(), top > 0.006, let a = env.firstIndex(where: { $0 > top * 0.10 }), let z = env.lastIndex(where: { $0 > top * 0.08 }) else { return false }
        let from = max(0, (a - 3) * w), to = min(n, (z + 8) * w), len = to - from
        var peak: Float = 0.001
        for i in from..<to { peak = max(peak, abs(x[i])) }
        guard let o = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(len)), let y = o.floatChannelData?[0] else { return false }
        o.frameLength = AVAudioFrameCount(len)
        for i in 0..<len { y[i] = x[from + i] * 0.85 / peak * min(1, Float(i) / 400) * min(1, Float(len - i) / 1200) }
        try? FileManager.default.createDirectory(at: VoicePack.mineFolder, withIntermediateDirectories: true)
        let u = VoicePack.mineFolder.appendingPathComponent(line.k + ".m4a")
        try? FileManager.default.removeItem(at: u)
        guard let out = try? AVAudioFile(forWriting: u, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 80000]) else { return false }
        return (try? out.write(from: o)) != nil
    }
    func listen() {
        player = try? AVAudioPlayer(contentsOf: VoicePack.mineFolder.appendingPathComponent(line.k + ".m4a"))
        player?.play()
    }
    func move(_ d: Int) { finish(); index = min(VoiceLine.all.count - 1, max(0, index + d)) }
    func close() {
        finish()
        player?.stop()
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        SoundEngine.shared.resume()
    }
}

struct RecordVoiceView: View {
    var onClose: () -> Void
    @State private var r = VoiceRecorder()
    var body: some View {
        Sheet(title: "录我的声音包", back: true, onClose: onClose) {
            VStack(spacing: 14) {
                Text("第 \(r.index + 1) 句，共 \(VoiceLine.all.count) 句 · 已录 \(r.done.count) 句").font(.system(size: 14, weight: .semibold)).foregroundStyle(Flat.sub)
                Text(r.line.zh).font(.system(size: 44, weight: .black)).lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 20)
                if r.denied { Text("没有麦克风权限。到 设置 → 上桌麻将 里打开麦克风。").font(.system(size: 14, weight: .bold)).foregroundStyle(Flat.red) }
                else { Text(r.done.contains(r.line.k) ? "这句录过了，再录会替换" : "像平时打牌那样喊出来").font(.system(size: 14)).foregroundStyle(Flat.sub) }
                HStack(spacing: 14) {
                    icon("chevron.left", "上一句") { r.move(-1) }
                    Button { if r.recording { r.finish() } else { Task { await r.begin() } } } label: {
                        Label(r.recording ? "说完了" : "开始录", systemImage: r.recording ? "stop.fill" : "mic.fill").font(.system(size: 20, weight: .black)).frame(width: 190, height: 62)
                    }
                    .buttonStyle(FlatButtonStyle(fill: r.recording ? Flat.ink : Flat.red, fg: .white, radius: 31))
                    icon("speaker.wave.2.fill", "听一下") { r.listen() }.disabled(!r.done.contains(r.line.k)).opacity(r.done.contains(r.line.k) ? 1 : 0.35)
                    icon("chevron.right", "下一句") { r.move(1) }
                }
                Text("没录的句子会用默认嗓子补上。录音只存在这台设备上。").font(.system(size: 12)).foregroundStyle(Flat.sub)
            }
        }
        .onDisappear { r.close() }          // 不管怎么离开，都把麦克风关掉、声音接回来
    }
    private func icon(_ n: String, _ l: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Image(systemName: n).font(.system(size: 18, weight: .heavy)).frame(width: 58, height: 58) }.buttonStyle(FlatButtonStyle(fill: Flat.card, radius: 29)).accessibilityLabel(l)
    }
}
