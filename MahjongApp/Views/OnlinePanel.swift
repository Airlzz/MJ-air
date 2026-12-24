import SwiftUI
import MahjongCore

/// 好友同桌：输房号或者开一桌 → 选人物、等人 → 开打。
struct OnlinePanel: View {
    let link: RoomLink
    var onClose: () -> Void
    @State private var code = ""
    @State private var changing = false          // 改服务器地址
    @State private var tuning = false            // 改牌局参数
    @State private var strangers = false         // 正在匹配
    @State var variant: VariantID
    @State private var host = RoomLink.savedHost == RoomLink.lan ? "" : RoomLink.savedHost

    var body: some View {
        Sheet(title: title, back: tuning || changing, onClose: back) {
            Group {
                if changing { address }
                else if tuning { tune }
                else if let r = link.room { RoomView(link: link, room: r, onTune: { tuning = true }, onLeave: leave) }
                else if link.matching != nil { matching }
                else { menu }
            }
            .padding(.horizontal, 22).padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {                       // 提示浮在上面，不推动按键
                if let n = link.notice ?? link.closedReason {
                    Text(n).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 36)
                        .background(Capsule().fill(Flat.red)).allowsHitTesting(false).transition(.opacity)
                }
            }
        }
        .overlay(alignment: .topTrailing) { signal.padding(.top, 24).padding(.trailing, 70) }
        .onAppear { link.connect() }
        .animation(.easeOut(duration: 0.18), value: tuning)
        .animation(.easeOut(duration: 0.18), value: link.room == nil)
        .animation(.easeOut(duration: 0.18), value: link.notice)
    }
    private var title: String { changing ? "服务器地址" : tuning ? "牌局参数" : link.room != nil ? "房间" : "好友同桌" }
    private func back() {
        if changing { changing = false; return }
        if tuning { tuning = false; return }
        link.notice = nil
        if link.room != nil { leave(); return }
        if link.matching != nil { link.leaveRoom(); return }
        link.rest()
        onClose()
    }
    private func leave() { link.leaveRoom(); code = "" }

    /// 连接状况，一直看得到。
    private var signal: some View {
        let (c, t): (Color, String) = {
            switch link.state {
            case .online: return (Flat.green, link.delay.map { "\($0) 毫秒" } ?? "已连上")
            case .failed: return (Flat.red, "没连上，点这里重试")
            case .off: return (Flat.sub, "")
            default: return (Color(red: 0.80, green: 0.52, blue: 0.08), "正在连接")
            }
        }()
        return Button { if case .failed = link.state { link.connect() } } label: {
            HStack(spacing: 6) { Circle().fill(c).frame(width: 8, height: 8); Text(t).font(.system(size: 13, weight: .bold)).monospacedDigit() }.foregroundStyle(c).padding(.horizontal, 10).frame(height: 32)
        }
        .buttonStyle(.plain)
    }

    // MARK: 菜单：左边开房，右边输房号

    private var menu: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("开一桌").font(.system(size: 20, weight: .black))
                HStack(spacing: 0) {
                    Text(variant.short).font(.system(size: 28, weight: .black)).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 4)
                    arrow("chevron.left", "上一种玩法", -1); arrow("chevron.right", "下一种玩法", 1)
                }
                let r = RuleOptions.apply(to: .preset(variant))
                Button { tuning = true } label: {
                    HStack { Text(brief(r)).font(.system(size: 14, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading); Spacer(minLength: 6); Text("改").font(.system(size: 14, weight: .black)).foregroundStyle(Flat.blue) }.padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(FlatButtonStyle(fill: Flat.ink.opacity(0.05), radius: 14)).accessibilityLabel("牌局参数：\(brief(r))，点一下修改")
                Spacer(minLength: 0)
                Button { link.ask(.create(rules: r, handWash: Pref.handWash)) } label: { label("开房", busy: isCreate).frame(maxWidth: .infinity, minHeight: 54) }.buttonStyle(FlatButtonStyle(fill: Flat.green, fg: .white, radius: 27)).disabled(link.asking != nil)
                HStack {
                    Button { link.ask(.match(rules: r)) } label: { Text("跟陌生人凑一桌").font(.system(size: 14, weight: .bold)).frame(minHeight: 40) }.disabled(link.asking != nil)
                    Spacer()
                    Button { changing = true } label: { Text("换服务器").font(.system(size: 14, weight: .bold)).frame(minHeight: 40) }
                }
                .buttonStyle(.plain).foregroundStyle(Flat.sub)
            }
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity).background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Flat.card))
            VStack(spacing: 10) {
                HStack { Text("输房号").font(.system(size: 20, weight: .black)); Spacer(); if isJoin { ProgressView().tint(Flat.ink) } }
                HStack(spacing: 6) {
                    ForEach(0..<6, id: \.self) { i in
                        Text(i < code.count ? String(Array(code)[i]) : " ").font(.system(size: 28, weight: .black)).monospacedDigit().frame(maxWidth: .infinity, minHeight: 48)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Flat.ink.opacity(0.05)).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Flat.blue, lineWidth: i == code.count ? 2 : 0)))
                    }
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("房号 \(code)")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 3), spacing: 7) {
                    ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", "粘贴", "0", "删"], id: \.self) { k in
                        Button { press(k) } label: { Text(k).font(.system(size: k.first!.isNumber ? 22 : 15, weight: .bold)).frame(maxWidth: .infinity, minHeight: 39) }.buttonStyle(FlatButtonStyle(fill: Flat.ink.opacity(0.05), radius: 12))
                    }
                }
            }
            .padding(16).frame(width: 318).frame(maxHeight: .infinity).background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Flat.card))
        }
    }
    private var isCreate: Bool { if case .create = link.asking { return true }; if case .match = link.asking { return true }; return false }
    private var isJoin: Bool { if case .join = link.asking { return true }; return false }
    private func label(_ t: String, busy: Bool) -> some View { HStack(spacing: 8) { if busy { ProgressView().tint(.white) }; Text(t).font(.system(size: 19, weight: .black)) } }
    private func brief(_ r: RuleSet) -> String { r.parameters.prefix(4).map { "\($0.0) \($0.1)" }.joined(separator: " · ") + " · " + (Pref.handWash ? "手搓洗牌" : "自动洗牌") }
    private func arrow(_ i: String, _ t: String, _ d: Int) -> some View {
        Button { let all = VariantID.allCases, k = all.firstIndex(of: variant)!; variant = all[(k + d + all.count) % all.count] } label: { Image(systemName: i).font(.system(size: 16, weight: .heavy)).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(t)
    }
    private func press(_ k: String) {
        link.notice = nil
        if k == "删" { _ = code.popLast() }
        else if k == "粘贴" { let d = (UIPasteboard.general.string ?? "").split { !$0.isNumber }.first { $0.count == 6 }; if let d { code = String(d) } else { link.notice = "剪贴板里没有 6 位房号" } }
        else if code.count < 6 { code += k }
        if code.count == 6, k != "删" { link.ask(.join(code: code)); Task { try? await Task.sleep(for: .seconds(1.2)); if link.room == nil, link.asking == nil { code = "" } } }
    }

    private var tune: some View {
        OptionsView(rules: link.room?.rules ?? RuleOptions.apply(to: .preset(variant)), online: true, action: "用这套") { r in
            RuleOptions.save(r)
            if link.room?.iAmHost == true { link.send(.retune(rules: r, handWash: Pref.handWash)) }
            tuning = false
        }
        .padding(.horizontal, -22).padding(.bottom, -16)
    }
    private var address: some View {
        VStack(spacing: 14) {
            Text("留空就连三个敌人的服务器。也可以填自己电脑的地址，比如 192.168.1.8。").font(.system(size: 14)).foregroundStyle(Flat.sub)
            TextField("默认服务器", text: $host).font(.system(size: 24, weight: .bold)).multilineTextAlignment(.center).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(.horizontal, 16).frame(width: 340, height: 56).background(RoundedRectangle(cornerRadius: 16).fill(Flat.card))
            HStack(spacing: 12) {
                Button { use(host) } label: { Text("连接").font(.system(size: 18, weight: .black)).frame(width: 170, height: 52) }.buttonStyle(FlatButtonStyle(fill: Flat.green, fg: .white, radius: 26))
                Button { use(RoomLink.lan) } label: { Text("找同一 Wi-Fi 的").font(.system(size: 18, weight: .bold)).frame(width: 190, height: 52) }.buttonStyle(FlatButtonStyle(fill: Flat.card, radius: 26))
            }
        }
    }
    private func use(_ h: String) { RoomLink.savedHost = h; link.disconnect(); changing = false; link.connect() }
    private var matching: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large).tint(Flat.ink)
            Text("正在找打\(variant.short)的人").font(.system(size: 22, weight: .black))
            Text("现在有 \(link.matching?.waiting ?? 1) 个人。\(link.matching?.seconds ?? 15) 秒内凑不齐，就由电脑补位").font(.system(size: 14)).foregroundStyle(Flat.sub)
        }
    }
}

/// 房间：房号、四个座位、选人物、开打。
struct RoomView: View {
    let link: RoomLink
    let room: RoomInfo
    var onTune: () -> Void
    var onLeave: () -> Void
    private func look(_ i: Int) -> Guise? { i == 0 ? link.look : room.seats[i].look.flatMap(Guise.init(wire:)) }
    var body: some View {
        let taken = Set((1..<4).compactMap { room.seats[$0].empty ? nil : look($0)?.who })
        VStack(spacing: 11) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: -2) {
                    Text("房号").font(.system(size: 12, weight: .semibold)).foregroundStyle(Flat.sub)
                    Text(room.code).font(.system(size: 38, weight: .black)).monospacedDigit().tracking(3)
                }
                .accessibilityElement(children: .combine)
                ShareLink(item: "来打\(room.rules.variant.short)！三个敌人房号 \(room.code)。打开游戏，点“好友同桌”，复制这条再点“粘贴”就能坐下。") {
                    Label("发给朋友", systemImage: "square.and.arrow.up").font(.system(size: 15, weight: .bold)).padding(.horizontal, 16).frame(height: 44)
                }
                .buttonStyle(FlatButtonStyle(fill: Flat.blue, fg: .white, radius: 22))
                Spacer(minLength: 0)
                ForEach(0..<4, id: \.self) { i in chair(i) }
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack { Text("你用谁上桌").font(.system(size: 15, weight: .heavy)); Spacer(); Text("同桌已经选了的不能再选").font(.system(size: 12, weight: .medium)).foregroundStyle(Flat.sub) }
                ScrollViewReader { r in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Persona.all) { p in
                                let on = p.id == link.look.who, busy = taken.contains(p.id)
                                Button { link.choose(p) } label: {
                                    VStack(spacing: 0) {
                                        PersonaFace(persona: p).frame(width: 78, height: 78).background(Color(red: 0.85, green: 0.89, blue: 0.88)).clipped()
                                        Text(busy ? "有人了" : p.name).font(.system(size: 13, weight: .bold)).lineLimit(1).frame(height: 25)
                                    }
                                }
                                .buttonStyle(FlatButtonStyle(fill: on ? Flat.green : Flat.paper, fg: on ? .white : Flat.ink, radius: 14)).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .disabled(busy).opacity(busy ? 0.42 : 1).id(p.id).accessibilityLabel(p.name + (busy ? "，有人选了" : "")).accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }
                    .onAppear { r.scrollTo(link.look.who, anchor: .center) }
                }
            }
            .padding(12).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Flat.card))
            HStack(spacing: 10) {
                Button(action: onLeave) { Text("退房").font(.system(size: 15, weight: .bold)).padding(.horizontal, 20).frame(height: 50) }.buttonStyle(FlatButtonStyle(fill: Flat.card, radius: 25))
                Text(room.rules.variant.short + " · " + room.rules.parameters.prefix(4).map { "\($0.0) \($0.1)" }.joined(separator: " · ") + (room.handWash ? " · 手搓" : "")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Flat.sub).lineLimit(2)
                if room.iAmHost { Button(action: onTune) { Text("改参数").font(.system(size: 14, weight: .black)).foregroundStyle(Flat.blue).frame(height: 44) }.buttonStyle(.plain) }
                Spacer(minLength: 0)
                if room.iAmHost {
                    let n = room.seats.filter { !$0.empty }.count
                    Button { link.send(.start) } label: { Text(n == 4 ? "开打" : "开打（电脑补 \(4 - n) 个）").font(.system(size: 18, weight: .black)).padding(.horizontal, 26).frame(height: 50) }.buttonStyle(FlatButtonStyle(fill: Flat.green, fg: .white, radius: 25))
                } else { HStack(spacing: 8) { ProgressView().tint(Flat.ink); Text("等房主开始").font(.system(size: 16, weight: .bold)) } }
            }
        }
    }
    private func chair(_ i: Int) -> some View {
        let s = room.seats[i], g = look(i)
        return VStack(spacing: 3) {
            ZStack {
                if s.empty { Circle().strokeBorder(Flat.ink.opacity(0.25), style: StrokeStyle(lineWidth: 2, dash: [5, 5])); Image(systemName: "plus").font(.system(size: 15, weight: .bold)).foregroundStyle(Flat.ink.opacity(0.35)) }
                else if let g { PersonaFace(persona: g.persona).scaleEffect(1.45, anchor: .init(x: 0.5, y: 0.30)).background(Flat.felt).clipShape(Circle()) }
                else { Circle().fill(Flat.blue); Text(String(s.name.prefix(1))).font(.system(size: 20, weight: .black)).foregroundStyle(.white) }
            }
            .frame(width: 48, height: 48).opacity(s.empty || s.online ? 1 : 0.4)
            Text(s.empty ? "空位" : s.online ? s.name : "掉线了").font(.system(size: 12, weight: .bold)).foregroundStyle(s.empty ? Flat.sub : Flat.ink).lineLimit(1)
        }
        .frame(width: 62).accessibilityElement(children: .combine)
    }
}
