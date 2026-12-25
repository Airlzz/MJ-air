import SwiftUI

/// 手牌大小：小牌到大牌。
struct SizeSlider: View {
    @Binding var size: Double
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "rectangle.portrait").font(.system(size: 13, weight: .bold)).accessibilityHidden(true)
            Slider(value: $size, in: Pref.tileSizes, step: 0.05).tint(Flat.green).accessibilityLabel("手牌大小")
            Image(systemName: "rectangle.portrait").font(.system(size: 22, weight: .bold)).accessibilityHidden(true)
        }
    }
}

/// 设置中心。每一项改完立刻生效，牌局中也能打开。
struct SettingsPanel: View {
    var onClose: () -> Void
    var onChange: () -> Void
    enum Tab: String, CaseIterable { case sound = "声音", table = "牌局", view = "画面", about = "关于" }
    @State private var tab: Tab = ProcessInfo.processInfo.environment["MJ_TAB"].flatMap(Tab.init) ?? .sound

    @AppStorage("sfxOn") private var sfxOn = true
    @AppStorage("voiceOn") private var voiceOn = true
    @AppStorage("ambientOn") private var ambientOn = true
    @AppStorage("sfxVolume") private var sfxVolume = 0.9
    @AppStorage("voiceVolume") private var voiceVolume = 0.9
    @AppStorage("ambientVolume") private var ambientVolume = 0.5
    @AppStorage("dialect") private var dialect = "auto"
    @AppStorage("musicOn") private var musicOn = true
    @AppStorage("musicVolume") private var musicVolume = 0.4
    @AppStorage("tileSize") private var tileSize = 1.5
    @AppStorage("tileSpot") private var tileSpot = 0
    @AppStorage("pace") private var pace = 1
    @AppStorage("handWash") private var handWash = false
    @AppStorage("oneTap") private var oneTap = false
    @AppStorage("showWaits") private var showWaits = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("renderWidth") private var renderWidth = -1
    @AppStorage("frameRate") private var frameRate = 60
    @AppStorage("coolDown") private var coolDown = true
    @AppStorage("chatter") private var chatter = true
    @State private var recordingVoice = false
    @AppStorage("cameraMode") private var cameraMode = CameraMode.lookUp.rawValue
    @State private var asking = false

    private var snapshot: String { "\(sfxOn)\(voiceOn)\(ambientOn)\(sfxVolume)\(voiceVolume)\(ambientVolume)\(dialect)\(pace)\(musicOn)\(musicVolume)\(tileSize)\(tileSpot)" }

    var body: some View {
        if recordingVoice { RecordVoiceView { recordingVoice = false; onChange() } } else { main }
    }

    private var main: some View {
        Sheet(title: "设置", onClose: onClose) {
            HStack(alignment: .top, spacing: 22) {
                VStack(spacing: 4) {
                    ForEach(Tab.allCases, id: \.self) { t in
                        let on = t == tab
                        Button { tab = t } label: { Text(t.rawValue).font(.system(size: 16, weight: .bold)).frame(width: 104, height: 44) }
                            .buttonStyle(FlatButtonStyle(fill: on ? Flat.ink : .clear, fg: on ? .white : Flat.sub, radius: 14))
                            .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) { page }.frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20).background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Flat.card)).padding(.bottom, 18)
                }
                .id(tab)
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(.horizontal, 20)
        }
        .onChange(of: snapshot) { onChange() }
        .alert("恢复默认设置？", isPresented: $asking) {
            Button("恢复", role: .destructive) { Pref.reset(); onChange() }
            Button("取消", role: .cancel) {}
        } message: { Text("昵称和战绩会保留。") }
    }

    @ViewBuilder private var page: some View {
        switch tab {
        case .sound:
            VoicePicker(onRecord: { recordingVoice = true }, onChange: onChange)
            volume("音乐", "轻轻的背景曲子，牌友说话时自动压低", $musicOn, $musicVolume)
            volume("牌声", "出牌、骰子、洗牌机", $sfxOn, $sfxVolume)
            volume("报牌", "碰、杠、胡和牌名", $voiceOn, $voiceVolume)
            volume("环境", "棋牌室里远处的动静", $ambientOn, $ambientVolume)
            line("牌友闲聊", "等久了催你，赢了会得意") { flip($chatter, "牌友闲聊") }
            line("口音", "跟玩法走：广东、港式说粤语，台湾用台湾腔") { Choice(options: [("auto", "跟玩法走"), ("zh-CN", "普通话"), ("zh-HK", "粤语")], pick: $dialect) }
        case .table:
            line("手牌大小", "越大越好点。十六张的玩法放不下时会自动收一点") { SizeSlider(size: $tileSize).frame(width: 236) }
            line("手牌位置", "碰杠以后剩下的牌往哪边靠") { Choice(options: [(-1, "靠左"), (0, "居中"), (1, "靠右")], pick: $tileSpot) }
            line("洗牌", handWash ? "木桌，四个人一起搓，骰子用手抛" : "自动麻将机") { Choice(options: [(false, "自动洗牌"), (true, "手搓洗牌")], pick: $handWash) }
            line("节奏", "牌友想牌和动作的快慢") { Choice(options: [(0, "慢慢打"), (1, "平常"), (2, "利索点")], pick: $pace) }
            line("出牌", oneTap ? "点一下就打出去，小心手滑" : "第一下抽起来，第二下打出去") { Choice(options: [(false, "点两下"), (true, "点一下")], pick: $oneTap) }
            line("听牌提示", "听牌后显示在等哪几张") { flip($showWaits, "听牌提示") }
            line("震动", "轮到你出牌时震一下") { flip($haptics, "震动") }
        case .view:
            line("坐下后的视角", "牌局里右上角也能换") { Choice(options: [(CameraMode.lookUp.rawValue, "抬头"), (CameraMode.seat.rawValue, "低头看牌"), (CameraMode.overhead.rawValue, "俯视"), (CameraMode.cinematic.rawValue, "侧位")], pick: $cameraMode) }
            line("分辨率", resolutionNote) { Choice(options: Graphics.widths, pick: $renderWidth) }
            line("帧率", frameRate > Graphics.maxRate ? "这台设备的屏幕最高 \(Graphics.maxRate) 帧，会按 \(Graphics.maxRate) 帧显示" : "越高越顺，也越费电") { Choice(options: Graphics.rates, pick: $frameRate) }
            line("发热时自动降档", "机身烫了先降分辨率和帧率，凉下来再恢复") { flip($coolDown, "发热时自动降档") }
        case .about:
            VStack(alignment: .leading, spacing: 6) {
                Text("三个敌人 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.system(size: 20, weight: .black))
                Text("坐下之前是朋友。").font(.system(size: 14))
            }
            note("禁止赌博", "本游戏不涉及赌博，仅供娱乐，禁止赌博。积分只记胜负，没有充值，不能兑换，也不能转让。请勿用本游戏的结果进行任何形式的赌博。")
            note("你的数据", "昵称、设置、战绩和换好的脸只存在这台手机上，不会上传。自拍照片贴完就删，从不保存。")
            note("人物模型", credits)
            line("恢复默认", "声音、牌局、画面都改回刚装好的样子") {
                Button { asking = true } label: { Text("恢复").font(.system(size: 15, weight: .bold)).frame(width: 84, height: 40) }.buttonStyle(.flat)
            }
        }
    }

    private var resolutionNote: String {
        switch renderWidth {
        case 3840: return frameRate == 120 ? "3840 像素宽。4K 加 120 帧非常费电，机身会明显发热" : "3840 像素宽，比屏幕还细，边缘最干净，费电"
        case 1280: return "1280 像素宽，最省电"
        case 1920: return "1920 像素宽，看着差不多，省电不少"
        case -1: return "按机型挑，清楚又不烫手"
        default: return "跟屏幕一样细，比自动费电"
        }
    }

    private static let mit = "Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the \"Software\"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions: The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."
    private var credits: String {
        "全部 28 位，以及走路、坐下、聊天等真人动作：Microsoft Rocketbox Avatar Library，版权所有 (c) 2020 Microsoft，MIT 协议（有改动：烘焙阴影、加毛孔凹凸、眼睛和部分头发换色、压缩贴图、挑选表情、加了捏脸）。github.com/microsoft/Microsoft-Rocketbox\n\n" + Self.mit + "\n\n"
        + "人声：由 Kokoro-82M-v1.1-zh（hexgrad）和 CosyVoice-300M-SFT（FunAudioLLM）生成，均为 Apache License 2.0。\n\n背景音乐：自己写谱、自己合成，没有用别人的录音。"
    }

    private func line<C: View>(_ t: String, _ sub: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.system(size: 16, weight: .heavy))
                Text(sub).font(.system(size: 12)).foregroundStyle(Flat.sub).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            c().fixedSize()
        }
        .frame(minHeight: 44)
    }
    private func note(_ t: String, _ s: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.system(size: 15, weight: .heavy))
            Text(s).font(.system(size: 13)).lineSpacing(3).foregroundStyle(Flat.sub).textSelection(.enabled)
        }
    }
    private func flip(_ on: Binding<Bool>, _ name: String) -> some View {
        Toggle(name, isOn: on).labelsHidden().tint(Flat.green)
    }
    private func volume(_ t: String, _ sub: String, _ on: Binding<Bool>, _ v: Binding<Double>) -> some View {
        line(t, sub) {
            HStack(spacing: 14) {
                Slider(value: v, in: 0...1) { editing in if !editing { SoundEngine.shared.play(.clack) } }
                    .tint(Flat.ink).frame(width: 190).disabled(!on.wrappedValue).opacity(on.wrappedValue ? 1 : 0.4).accessibilityLabel("\(t)音量")
                flip(on, t)
            }
        }
    }
}
