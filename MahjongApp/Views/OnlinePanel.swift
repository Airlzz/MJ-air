import SwiftUI
import MahjongCore

/// 好友同桌：连服务器 → 开房 / 输房号 / 匹配 → 等人 → 开打。
struct OnlinePanel: View {
    let link: RoomLink
    var onClose: () -> Void
    @State private var step = Step.menu
    @State private var code = ""
    @State var variant: VariantID
    @State private var host = RoomLink.savedHost == RoomLink.lan ? "" : RoomLink.savedHost
    enum Step { case menu, create, join, match, address }

    var body: some View {
        Sheet(title: title, back: step != .menu && link.room == nil, onClose: back) {
            VStack(spacing: 14) {
                if let r = link.room { room(r) } else {
                    switch link.state {
                    case .online: if link.matching != nil { matching } else { menu }
                    default: if step == .address { address } else { status }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // 提示浮在上面，不推动按键
            .overlay(alignment: .bottom) {
                if let n = link.notice {
                    Text(n).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Capsule().fill(Flat.green)).padding(.bottom, 6).allowsHitTesting(false).transition(.opacity)
                }
            }
        }
        .onAppear { link.connect() }
        .animation(.easeOut(duration: 0.2), value: step)
    }
    private var title: String {
        if link.room != nil { return "等人到齐" }
        switch step { case .create: return "开一桌"; case .join: return "输房号"; case .match: return "匹配对手"; case .address: return "服务器地址"; case .menu: return "好友同桌" }
    }
    private func back() {
        link.notice = nil
        if link.room != nil { link.leaveRoom(); step = .menu; return }
        if link.matching != nil { link.leaveRoom(); step = .menu; return }
        if step != .menu { step = .menu; return }
        link.disconnect()
        onClose()
    }

    // MARK: 没连上

    @ViewBuilder private var status: some View {
        if case .failed(let why) = link.state {
            Text("没连上").font(.system(size: 26, weight: .black))
            Text(why).font(.system(size: 14)).foregroundStyle(Flat.sub).multilineTextAlignment(.center).frame(maxWidth: 460)
            HStack(spacing: 12) {
                big("再试一次", Flat.ink) { link.connect() }
                big("换服务器", Flat.card, fg: Flat.ink) { step = .address }
            }
        } else {
            ProgressView().controlSize(.large).tint(Flat.ink)
            Text(link.state == .searching ? "正在同一个 Wi-Fi 里找服务器…" : link.state == .lost ? "断线了，正在重连…" : "正在连接…").font(.system(size: 17, weight: .bold))
            Button("换服务器") { step = .address }.font(.system(size: 14, weight: .semibold)).foregroundStyle(Flat.sub).frame(minHeight: 44)
        }
    }
    private var address: some View {
        VStack(spacing: 14) {
            Text("留空就连三个敌人的服务器。也可以填自己电脑的地址，比如 192.168.1.8。").font(.system(size: 14)).foregroundStyle(Flat.sub)
            TextField("默认服务器", text: $host).font(.system(size: 24, weight: .bold)).multilineTextAlignment(.center).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(.horizontal, 16).frame(width: 340, height: 56).background(RoundedRectangle(cornerRadius: 16).fill(Flat.card))
            HStack(spacing: 12) {
                big("连接", Flat.ink) { use(host) }
                big("找同一 Wi-Fi 的", Flat.card, fg: Flat.ink) { use(RoomLink.lan) }
            }
        }
    }
    private func use(_ h: String) { RoomLink.savedHost = h; link.disconnect(); step = .menu; link.connect() }

    // MARK: 菜单

    @ViewBuilder private var menu: some View {
        switch step {
        case .create, .match:
            VStack(spacing: 14) {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(RuleSet.allPresets, id: \.variant) { r in
                            let on = r.variant == variant
                            Button { variant = r.variant } label: { Text(r.variant.short).font(.system(size: 15, weight: .bold)).frame(maxWidth: .infinity, minHeight: 46) }
                                .buttonStyle(FlatButtonStyle(fill: on ? PlayPanel.color(r.variant) : Flat.card, fg: on ? .white : Flat.ink))
                                .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
                big(step == .create ? "开房" : "开始匹配", Flat.green) {
                    link.notice = nil
                    let r = RuleOptions.apply(to: .preset(variant))
                    link.send(step == .create ? .create(rules: r, handWash: Pref.handWash) : .match(rules: r))
                }
            }
        case .join: keypad
        default:
            HStack(spacing: 14) {
                card("开一桌", "拿到房号，发给朋友", "plus", Flat.green) { step = .create }
                card("输房号", "朋友已经开好了", "number", Flat.blue) { step = .join }
                card("匹配", "跟别人凑一桌，人不够电脑补", "shuffle", Flat.ink) { step = .match }
            }
        }
    }
    private func card(_ t: String, _ sub: String, _ icon: String, _ c: Color, _ a: @escaping () -> Void) -> some View {
        Button { link.notice = nil; a() } label: {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: icon).font(.system(size: 26, weight: .heavy))
                Spacer()
                Text(t).font(.system(size: 26, weight: .black))
                Text(sub).font(.system(size: 13, weight: .semibold)).opacity(0.92).multilineTextAlignment(.leading)
            }
            .padding(18).frame(maxWidth: .infinity, maxHeight: 190, alignment: .leading)
        }
        .buttonStyle(FlatButtonStyle(fill: c, fg: .white, radius: 22))
    }
    private func big(_ t: String, _ c: Color, fg: Color = .white, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).font(.system(size: 18, weight: .black)).padding(.horizontal, 34).frame(minWidth: 170, minHeight: 52) }.buttonStyle(FlatButtonStyle(fill: c, fg: fg, radius: 26))
    }
    private var keypad: some View {
        HStack(spacing: 34) {
            VStack(spacing: 14) {
                HStack(spacing: 7) {
                    ForEach(0..<6, id: \.self) { i in
                        Text(i < code.count ? String(Array(code)[i]) : " ").font(.system(size: 34, weight: .black)).monospacedDigit().frame(width: 44, height: 58)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Flat.card))
                    }
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("房号 \(code)")
                Text("朋友开房后会看到 6 位房号").font(.system(size: 13)).foregroundStyle(Flat.sub)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(74), spacing: 8), count: 3), spacing: 8) {
                ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", "清空", "0", "删"], id: \.self) { k in
                    Button {
                        link.notice = nil
                        if k == "清空" { code = "" } else if k == "删" { _ = code.popLast() } else if code.count < 6 { code += k; if code.count == 6 { link.send(.join(code: code)) } }
                    } label: { Text(k).font(.system(size: k.first!.isNumber ? 22 : 15, weight: .bold)).frame(width: 74, height: 50) }
                    .buttonStyle(FlatButtonStyle(fill: Flat.card, radius: 14))
                }
            }
            .frame(width: 240)
        }
    }
    private var matching: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large).tint(Flat.ink)
            Text("正在找打\(variant.short)的人").font(.system(size: 22, weight: .black))
            Text("现在有 \(link.matching?.waiting ?? 1) 个人。\(link.matching?.seconds ?? 15) 秒内凑不齐，就由电脑补位").font(.system(size: 14)).foregroundStyle(Flat.sub)
        }
    }

    // MARK: 房间

    private func room(_ r: RoomInfo) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("房号").font(.system(size: 13, weight: .semibold)).foregroundStyle(Flat.sub)
                    Text(r.code).font(.system(size: 50, weight: .black)).monospacedDigit().tracking(4).textSelection(.enabled)
                }
                Spacer()
                ShareLink(item: "来打\(r.rules.variant.short)！三个敌人房号 \(r.code)。打开游戏，点“好友同桌”→“输房号”就能坐下。") {
                    Label("发给朋友", systemImage: "square.and.arrow.up").font(.system(size: 16, weight: .bold)).padding(.horizontal, 20).frame(height: 50)
                }
                .buttonStyle(FlatButtonStyle(fill: Flat.card, radius: 25))
            }
            HStack(spacing: 12) {
                ForEach(0..<4, id: \.self) { i in
                    let s = r.seats[i]
                    VStack(spacing: 6) {
                        if i == 0 { Portrait(size: 62) } else if s.empty {
                            Image(systemName: "plus").font(.system(size: 20, weight: .bold)).foregroundStyle(Flat.ink.opacity(0.35)).frame(width: 62, height: 62)
                                .background(Circle().strokeBorder(Flat.ink.opacity(0.22), style: StrokeStyle(lineWidth: 2, dash: [5, 5])))
                        } else { Text(String(s.name.prefix(1))).font(.system(size: 28, weight: .black)).foregroundStyle(.white).frame(width: 62, height: 62).background(Circle().fill([Flat.blue, Flat.green, Flat.green, Flat.ink][i])) }
                        Text(s.empty ? "空位" : s.name).font(.system(size: 14, weight: .bold)).foregroundStyle(s.empty ? Flat.sub : Flat.ink).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 14).background(RoundedRectangle(cornerRadius: 20).fill(Flat.card))
            HStack {
                Text("\(r.rules.variant.short) · \(r.handWash ? "手搓洗牌" : "自动洗牌")\(r.rules.scoring == .riichi ? "" : " · 底分 \(r.rules.baseScore)")").font(.system(size: 14, weight: .semibold)).foregroundStyle(Flat.sub)
                Spacer()
                if r.iAmHost {
                    let n = r.seats.filter { !$0.empty }.count
                    big(n == 4 ? "开打" : "开打（电脑补 \(4 - n) 个）", Flat.green) { link.send(.start) }
                } else { Text("等房主开始").font(.system(size: 17, weight: .bold)) }
            }
        }
    }
}
