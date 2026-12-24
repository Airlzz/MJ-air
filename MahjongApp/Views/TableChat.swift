import SwiftUI
import MahjongCore

/// 牌桌上的聊天：左边记录，右边现成的话，底下打字。
struct ChatPanel: View {
    @Bindable var controller: GameController
    @State private var draft = ""
    @FocusState private var typing: Bool
    private static let voices = ["c_hurry1", "c_hurry2", "c_good1", "c_good2", "c_bad1", "c_lose1", "c_win1"]

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("聊天").font(.system(size: 17, weight: .black))
                Spacer()
                if controller.link != nil {
                    Menu {
                        ForEach(1..<4, id: \.self) { s in
                            Button(controller.muted.contains(s) ? "恢复 \(controller.names[s])" : "屏蔽 \(controller.names[s])") { if controller.muted.remove(s) == nil { controller.muted.insert(s) } }
                        }
                    } label: { Image(systemName: "person.fill.xmark").font(.system(size: 14, weight: .bold)).frame(width: 40, height: 36) }.accessibilityLabel("屏蔽某个人")
                }
                Button { typing = false; controller.chatOpen = false } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .heavy)).frame(width: 40, height: 36) }.accessibilityLabel("关闭聊天")
            }
            HStack(alignment: .top, spacing: 10) {
                ScrollViewReader { r in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 7) {
                            if controller.chatLines.isEmpty { Text("说句话吧。").font(.system(size: 14)).opacity(0.7).padding(.top, 6) }
                            ForEach(controller.chatLines) { l in
                                (Text(l.seat == 0 ? "我  " : l.name + "  ").foregroundStyle(l.seat == 0 ? Paint.lamp : Color.white.opacity(0.66)).font(.system(size: 13, weight: .heavy)) + Text(l.text).font(.system(size: 15, weight: .semibold)))
                                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true).id(l.id)
                            }
                        }
                    }
                    .onChange(of: controller.chatLines.count) { if let x = controller.chatLines.last { withAnimation { r.scrollTo(x.id, anchor: .bottom) } } }
                    .onAppear { if let x = controller.chatLines.last { r.scrollTo(x.id, anchor: .bottom) } }
                }
                .frame(maxWidth: .infinity)
                if !typing {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 6) {
                            ForEach(Self.voices.filter { VoiceLine.table[$0] != nil }, id: \.self) { k in phrase(VoiceLine.table[k]!.zh, voice: true) { controller.shout(k) } }
                            ForEach(GameController.phrases, id: \.self) { t in phrase(t) { controller.chat(t) } }
                        }
                    }
                    .frame(width: 190)
                }
            }
            HStack(spacing: 8) {
                TextField("", text: $draft, prompt: Text("最多 40 个字").foregroundStyle(.white.opacity(0.55))).focused($typing).submitLabel(.send).onSubmit(send)
                    .font(.system(size: 16, weight: .semibold)).padding(.horizontal, 14).frame(height: 42).background(Capsule().fill(.white.opacity(0.14)))
                Button(action: send) { Text("发送").font(.system(size: 15, weight: .black)).foregroundStyle(Flat.ink).frame(width: 68, height: 42).background(Capsule().fill(Paint.lamp)) }.buttonStyle(.plain).disabled(draft.isEmpty).opacity(draft.isEmpty ? 0.5 : 1)
            }
        }
        .foregroundStyle(.white).padding(14)
        .frame(width: 440, height: typing ? 160 : 268)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.black.opacity(typing ? 0.94 : 0.88)))
        .offset(y: typing ? -54 : 0)            // 横屏键盘占掉下半屏，打字时整块提到顶上
        .animation(.easeOut(duration: 0.2), value: typing)
    }
    private func send() { let t = draft; draft = ""; controller.chat(t) }
    private func phrase(_ t: String, voice: Bool = false, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            HStack(spacing: 6) { if voice { Image(systemName: "speaker.wave.2.fill").font(.system(size: 11)).opacity(0.7) }; Text(t).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75); Spacer(minLength: 0) }
                .padding(.horizontal, 11).frame(height: 38).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.12))).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 投票：谁提的、谁同意了、还剩几秒。
struct BallotView: View {
    let ballot: Ballot
    let names: [String]
    var onVote: (Bool) -> Void
    @State private var born = Date()
    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 3) {
                Text(ballot.motion.title).font(.system(size: 22, weight: .black))
                Text(ballot.from == 0 ? "等大家表态，要全部同意才行" : "\(names[ballot.from]) 提的，要全部同意才行").font(.system(size: 14, weight: .semibold)).opacity(0.8)
            }
            HStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { s in
                    VStack(spacing: 5) {
                        Image(systemName: ballot.votes[s] == nil ? "ellipsis" : ballot.votes[s] == true ? "checkmark" : "xmark").font(.system(size: 17, weight: .black)).frame(width: 42, height: 42)
                            .foregroundStyle(ballot.votes[s] == nil ? Color.white : Flat.ink).background(Circle().fill(ballot.votes[s] == nil ? Color.white.opacity(0.18) : ballot.votes[s] == true ? Paint.lamp : Color(red: 1, green: 0.55, blue: 0.5)))
                        Text(names[s]).font(.system(size: 12, weight: .bold)).lineLimit(1)
                    }
                    .frame(width: 68).accessibilityElement(children: .ignore).accessibilityLabel("\(names[s])\(ballot.votes[s] == nil ? "还没表态" : ballot.votes[s] == true ? "同意" : "不同意")")
                }
            }
            if ballot.votes[0] == nil {
                HStack(spacing: 10) {
                    Button { onVote(false) } label: { Text("不同意").font(.system(size: 16, weight: .bold)).frame(width: 120, height: 46).background(Capsule().fill(.white.opacity(0.18))) }.buttonStyle(.plain)
                    Button { onVote(true) } label: {
                        TimelineView(.periodic(from: .now, by: 1)) { t in Text("同意（\(max(0, ballot.seconds - Int(t.date.timeIntervalSince(born))))）").font(.system(size: 16, weight: .black)).monospacedDigit().foregroundStyle(Flat.ink).frame(width: 140, height: 46).background(Capsule().fill(Paint.lamp)) }
                    }.buttonStyle(.plain)
                }
            }
        }
        .foregroundStyle(.white).padding(20).background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.black.opacity(0.78)))
        .onChange(of: ballot.id) { born = Date() }
    }
}

/// 离桌前再问一次。
struct LeaveConfirm: View {
    let online: Bool
    var onStay: () -> Void
    var onLeave: () -> Void
    var body: some View {
        ZStack {
            Color.black.opacity(0.5).padding(-400).ignoresSafeArea().onTapGesture(perform: onStay).accessibilityHidden(true)
            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    Text("确定离桌？").font(.system(size: 24, weight: .black))
                    Text(online ? "你一走，这一场就结束了，其他人直接看总账。" : "这一场到此结束，没打完的局不算。").font(.system(size: 15, weight: .medium)).foregroundStyle(Flat.sub).multilineTextAlignment(.center)
                }
                HStack(spacing: 12) {
                    Button(action: onLeave) { Text("离桌").font(.system(size: 17, weight: .bold)).foregroundStyle(Flat.red).frame(width: 130, height: 50) }.buttonStyle(FlatButtonStyle(fill: Flat.card, fg: Flat.red, radius: 25))
                    Button(action: onStay) { Text("接着打").font(.system(size: 17, weight: .black)).frame(width: 150, height: 50) }.buttonStyle(FlatButtonStyle(fill: Flat.green, fg: .white, radius: 25))
                }
            }
            .foregroundStyle(Flat.ink).padding(26).background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Flat.paper)).environment(\.colorScheme, .light)
        }
    }
}
