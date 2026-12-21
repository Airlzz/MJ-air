import SwiftUI
import MahjongCore

/// 界面语言：所有面板都是一张铺好台呢的牌桌，所有按钮都是一张牌。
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

/// 面板：一张俯视的牌桌，包边 + 台呢。
struct TablePanel<Content: View>: View {
    let title: String
    let titleText: String
    var onClose: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Word(name: title, height: 34).accessibilityHidden(false).accessibilityLabel(titleText).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .black)).foregroundStyle(Paint.ink).frame(width: 34, height: 32)
                }
                .buttonStyle(TileButtonStyle(depth: 4, radius: 8))
                .accessibilityLabel("关闭")
            }
            .padding(.leading, 20).padding(.trailing, 14).padding(.top, 10).padding(.bottom, 4)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Paint.tile)
        .background(Felt())
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.black.opacity(0.45), lineWidth: 2).blur(radius: 1))
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 27, style: .continuous).fill(LinearGradient(colors: [Color(red: 0.90, green: 0.87, blue: 0.83), Paint.rim, Color(red: 0.60, green: 0.56, blue: 0.51)], startPoint: .top, endPoint: .bottom)))
        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
        .environment(\.colorScheme, .dark)
    }
}

/// 一排小牌里选一张：选中的抽高、刻红字。
struct TileChoice<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var pick: T
    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.0) { o in
                let on = o.0 == pick
                Button { withAnimation(.spring(duration: 0.22)) { pick = o.0 } } label: {
                    Text(o.1).font(.system(size: 14, weight: .bold)).foregroundStyle(on ? Color.white : Paint.ink)
                        .padding(.horizontal, 12).frame(minWidth: 44, minHeight: 34)
                }
                .buttonStyle(TileButtonStyle(depth: 4, radius: 7, face: on ? Paint.red : Paint.tile, edge: on ? Color(red: 0.44, green: 0.04, blue: 0.10) : Paint.tileEdge))
                .offset(y: on ? -3 : 0)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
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
