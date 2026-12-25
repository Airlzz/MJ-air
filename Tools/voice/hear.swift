// 离线听写（macOS 26 以上自带的中文识别）：标准输入一行一个音频路径，标准输出一行一个听到的字。
// swiftc -O -parse-as-library Tools/voice/hear.swift -o /tmp/hear
import Speech
import AVFoundation
@main struct Hear { static func main() async {
  while let f = readLine() {
    var out = ""
    do {
      let t = SpeechTranscriber(locale: Locale(identifier: "zh_CN"), transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
      let a = SpeechAnalyzer(modules: [t])
      let r = Task { var s = ""; for try await x in t.results { s += String(x.text.characters) }; return s }
      if let e = try await a.analyzeSequence(from: try AVAudioFile(forReading: URL(fileURLWithPath: f))) { try await a.finalizeAndFinish(through: e) } else { await a.cancelAndFinishNow() }
      out = try await r.value
    } catch { out = "" }
    print(out.replacingOccurrences(of: "\n", with: "")); fflush(stdout)
  }
} }
