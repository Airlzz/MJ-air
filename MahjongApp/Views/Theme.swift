import SwiftUI
import MahjongCore

/// 界面语言：桌上的东西（开场、出牌按钮、结算）像牌和台呢；桌外的页面（主页、个人主页、各个面板）是干净的纸面和大字。
enum Paint {
    static let red = Color(red: 0.745, green: 0.10, blue: 0.204)        // 牌面三色漆
    static let green = Color(red: 0.086, green: 0.36, blue: 0.25)
    static let ink = Color(red: 0.118, green: 0.133, blue: 0.16)
    static let tile = Color(red: 0.965, green: 0.961, blue: 0.933)
    static let tileEdge = Color(red: 0.74, green: 0.725, blue: 0.67)
    static let felt = Color(red: 0.055, green: 0.30, blue: 0.20)
    static let rim = Color(red: 0.80, green: 0.765, blue: 0.72)         // 牌桌的灰褐色包边
    static let lamp = Color(red: 1.0, green: 0.80, blue: 0.40)          // 轮到谁，桌上亮的那盏橙灯
}

/// 魏碑标题字（Tools/make_menu.py 生成）。
struct Word: View {
    let name: String
    var height: CGFloat
    var color: Color = Paint.tile
    private static var cache: [String: UIImage] = [:]
    private var image: UIImage? {
        if let i = Self.cache[name] { return i }
        guard let u = Bundle.main.url(forResource: "w_" + name, withExtension: "png") ?? Bundle.main.url(forResource: "w_" + name, withExtension: "png", subdirectory: "UI"),
              let i = UIImage(contentsOfFile: u.path)?.withRenderingMode(.alwaysTemplate) else { return nil }
        Self.cache[name] = i
        return i
    }
    var body: some View {
        if let image { Image(uiImage: image).resizable().scaledToFit().frame(height: height).foregroundStyle(color).accessibilityHidden(true) }
    }
}

/// 一张牌的外形：牌面 + 下面露出来的厚度。按下去会陷一点。
struct TileShape: ViewModifier {
    var depth: CGFloat = 5
    var radius: CGFloat = 9
    var pressed = false
    var face: Color = Paint.tile
    var edge: Color = Paint.tileEdge
    func body(content: Content) -> some View {
        let sink = pressed ? depth - 1 : 0
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(face)
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.55), .clear, .black.opacity(0.05)], startPoint: .top, endPoint: .bottom)))
            )
            .offset(y: sink)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(edge)
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(LinearGradient(colors: [.clear, .black.opacity(0.22)], startPoint: .center, endPoint: .bottom)))
                    .offset(y: depth)
            )
            .padding(.bottom, depth)
            .compositingGroup()
            .shadow(color: .black.opacity(0.32), radius: pressed ? 2 : 5, y: pressed ? 1 : 4)
    }
}

struct TileButtonStyle: ButtonStyle {
    var depth: CGFloat = 5
    var radius: CGFloat = 9
    var face: Color = Paint.tile
    var edge: Color = Paint.tileEdge
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(TileShape(depth: depth, radius: radius, pressed: configuration.isPressed, face: face, edge: edge))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, down in if down { SoundEngine.shared.play(.clack, volume: 0.5) } }
    }
}
extension ButtonStyle where Self == TileButtonStyle {
    static var tile: TileButtonStyle { TileButtonStyle() }
    static var redTile: TileButtonStyle { TileButtonStyle(face: Paint.red, edge: Color(red: 0.44, green: 0.04, blue: 0.10)) }
}

/// 台呢
struct Felt: View {
    private static let image: UIImage? = (Bundle.main.url(forResource: "felt", withExtension: "jpg") ?? Bundle.main.url(forResource: "felt", withExtension: "jpg", subdirectory: "Room")).flatMap { UIImage(contentsOfFile: $0.path) }
    var body: some View {
        ZStack {
            Paint.felt
            if let i = Self.image { Image(uiImage: i).resizable(resizingMode: .tile).opacity(0.55).blendMode(.overlay) }
            RadialGradient(colors: [.white.opacity(0.13), .clear, .black.opacity(0.30)], center: .top, startRadius: 10, endRadius: 620)
        }
        .clipped()
    }
}

/// 桌外页面的颜色：中红、發绿、筒蓝，加一张白纸。
enum Flat {
    static let ink = Color(red: 0.075, green: 0.085, blue: 0.10)
    static let sub = ink.opacity(0.62)
    static let line = ink.opacity(0.10)
    static let paper = Color(red: 0.945, green: 0.95, blue: 0.94)
    static let card = Color.white
    static let red = Color(red: 0.760, green: 0.240, blue: 0.190)
    static let green = Color(red: 0.035, green: 0.455, blue: 0.330)
    static let blue = Color(red: 0.125, green: 0.275, blue: 0.780)
    /// 图标的底色，开场、幕布都用它。
    static let felt = Color(red: 0.075, green: 0.420, blue: 0.300)
    static let night = Color(red: 0.020, green: 0.125, blue: 0.095)
}

/// 浮在 3D 画面上的东西只用这一种底：同一块磨砂玻璃，透出后面的房间，深浅一致。
struct Glass: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background { shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark) }
            .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1).allowsHitTesting(false) }
            .contentShape(shape)
    }
}
struct GlassButtonStyle: ButtonStyle {
    var radius: CGFloat
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .modifier(Glass(radius: radius))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? 0.12 : 0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, down in if down { SoundEngine.shared.play(.clack, volume: 0.4) } }
    }
}

/// 从雾里浮上来，一个接一个。
struct Rise: ViewModifier {
    var on: Bool
    var order: Double
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .offset(y: on || still ? 0 : 26)
            .blur(radius: on || still ? 0 : 9)
            .animation(.spring(duration: 0.75, bounce: 0.18).delay(on ? order * 0.09 : 0), value: on)
    }
}

/// 图标里那三张牌：0 發、1 中、2 白。敌人脸或者笑脸。
struct FoeFace: View {
    var index: Int
    var foe = true
    private static var cache: [String: UIImage] = [:]
    static func image(_ index: Int, _ foe: Bool) -> UIImage {
        let n = "\(foe ? "foe" : "friend")_\(index)"
        if let i = cache[n] { return i }
        let i = (Bundle.main.url(forResource: n, withExtension: "png") ?? Bundle.main.url(forResource: n, withExtension: "png", subdirectory: "UI")).flatMap { UIImage(contentsOfFile: $0.path) } ?? UIImage()
        cache[n] = i
        return i
    }
    var body: some View { Image(uiImage: Self.image(index, foe)).resizable().scaledToFit().accessibilityHidden(true) }
}

/// 平面按钮：按下去缩一点。
struct FlatButtonStyle: ButtonStyle {
    var fill: Color = Flat.card
    var fg: Color = Flat.ink
    var radius: CGFloat = 14
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(fg)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, down in if down { SoundEngine.shared.play(.clack, volume: 0.4) } }
    }
}
extension ButtonStyle where Self == FlatButtonStyle {
    static var flat: FlatButtonStyle { FlatButtonStyle() }
    static var flatInk: FlatButtonStyle { FlatButtonStyle(fill: Flat.ink, fg: .white) }
    static var flatRed: FlatButtonStyle { FlatButtonStyle(fill: Flat.red, fg: .white) }
}

/// 面板：一张白纸，标题大字，右上角关闭。
struct Sheet<Content: View>: View {
    let title: String
    var back = false
    var onClose: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if back { close("chevron.left", "返回") }
                Text(title).font(.system(size: 25, weight: .black)).accessibilityAddTraits(.isHeader)
                Spacer()
                if !back { close("xmark", "关闭") }
            }
            .padding(.leading, 24).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 8)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Flat.ink)
        .background(Flat.paper)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 30, y: 10)
        .environment(\.colorScheme, .light)
    }
    private func close(_ icon: String, _ label: String) -> some View {
        Button(action: onClose) { Image(systemName: icon).font(.system(size: 14, weight: .heavy)).frame(width: 40, height: 40) }
            .buttonStyle(FlatButtonStyle(fill: Flat.ink.opacity(0.07), radius: 20))
            .accessibilityLabel(label)
    }
}

/// 几个里选一个。
struct Choice<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var pick: T
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { o in
                let on = o.0 == pick
                Button { withAnimation(.spring(duration: 0.25)) { pick = o.0 }; SoundEngine.shared.play(.clack, volume: 0.35) } label: {
                    Text(o.1).font(.system(size: 14, weight: .bold)).foregroundStyle(on ? Color.white : Flat.ink.opacity(0.75))
                        .padding(.horizontal, 14).frame(minWidth: 46, minHeight: 38)
                        .background { if on { Capsule().fill(Flat.ink).matchedGeometryEffect(id: "on", in: ns) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Flat.ink.opacity(0.07)))
    }
}

/// 人物头像（Tools/convert_people.py 拍的半身照）。
struct PersonaFace: View {
    let persona: Persona
    private static var cache: [String: UIImage] = [:]
    static func image(_ p: Persona) -> UIImage {
        if let i = cache[p.id] { return i }
        let i = Persona.url(p.file + "_thumb", "png").flatMap { UIImage(contentsOfFile: $0.path) } ?? UIImage()
        cache[p.id] = i
        return i
    }
    var body: some View { Image(uiImage: Self.image(persona)).resizable().scaledToFill().accessibilityHidden(true) }
}
struct Portrait: View {
    var size: CGFloat
    var seat = 0
    var body: some View {
        ZStack {
            Flat.blue
            PersonaFace(persona: Cast.look(seat).persona).scaleEffect(1.45, anchor: .init(x: 0.5, y: 0.30))
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

extension VariantID {
    /// 主页和卡片上用的短名字。
    var short: String {
        switch self {
        case .sichuanBloodBattle: return "四川血战"
        case .hongzhong112: return "红中麻将"
        case .guangdongTuidao136: return "推倒胡"
        case .guangdong100: return "一百张"
        case .cantoneseJiPing: return "鸡平胡"
        case .hongKongOldStyle: return "港式麻将"
        case .guobiao: return "国标麻将"
        case .taiwan16: return "台湾十六张"
        case .riichi: return "日本立直"
        case .shanghai: return "上海敲麻"
        case .wuhan: return "武汉红中杠"
        case .changsha: return "长沙麻将"
        case .hangzhou: return "杭州麻将"
        case .dongbei: return "东北麻将"
        case .fuzhou: return "福州麻将"
        case .guiyang: return "贵阳捉鸡"
        }
    }
}

/// 禁赌提示，开场和主页都有。
struct NoGambling: View {
    var size: CGFloat = 12
    var body: some View {
        Text("本游戏不涉及赌博，仅供娱乐，禁止赌博").font(.system(size: size, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
    }
}
