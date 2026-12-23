import RealityKit
import UIKit
import MahjongCore

/// 主页的配色：右边那块色板跟着封面人物换。中、發、白三色给三位牌友，筒子蓝给自己（个人主页）。
struct Cover {
    let seat: Int
    let wall: UIColor
    let type: UIColor
    /// 色板是浅的，界面用深色字。
    let light: Bool

    static let all: [Cover] = [
        Cover(seat: 0, wall: UIColor(red: 0.125, green: 0.275, blue: 0.780, alpha: 1), type: UIColor(red: 0.125, green: 0.275, blue: 0.780, alpha: 1), light: false),
        Cover(seat: 1, wall: UIColor(red: 0.035, green: 0.455, blue: 0.330, alpha: 1), type: UIColor(red: 0.80, green: 0.95, blue: 0.62, alpha: 1), light: false),
        Cover(seat: 2, wall: UIColor(red: 0.890, green: 0.180, blue: 0.150, alpha: 1), type: UIColor(red: 0.890, green: 0.180, blue: 0.150, alpha: 1), light: false),
        Cover(seat: 3, wall: UIColor(red: 0.945, green: 0.950, blue: 0.940, alpha: 1), type: UIColor(red: 0.890, green: 0.180, blue: 0.150, alpha: 1), light: true),
    ]
}

/// 主页就在棋牌室里：牌桌空着，四个人在旁边喝茶（见 Lounge.swift），墙上是大字。
extension TableScene {
    private static let hideSigns = ProcessInfo.processInfo.environment["MJ_NOSIGN"] != nil      // 拍头像用

    func startLobby() async {
        showcaseOn = true
        lounge?.close()
        for s in 0..<4 { settle(s) }
        seats = Array(repeating: SeatModel(), count: 4)
        discardPlacement = [:]; horses = []; horseHits = []; selected = nil; raised = []; openIDs = []
        for c in Array(sticks.children) { c.removeFromParent() }
        setTurn(nil)
        setHomeMode()
        await hangSigns()
        setWinds(dealer: 0)
        let all = RuleSet.sichuan.tileSet.makeTiles().shuffled()
        await prepareTiles(all)
        guard showcaseOn else { return }
        // 牌桌收拾好了，四方牌墙码得整整齐齐，等人来
        buildWall(tiles: all, dealer: 0, dice: [3, 4])
        for t in all { if let e = entities[t.id], let tr = wallTransforms[t.id] { e.transform = tr } }
        for c in characters { c.setInterest(nil); c.setPosture(0, seconds: 0) }
        let l = Lounge(self)
        lounge = l
        l.open()
        l.cut()
        for (_, e) in signs { e.isEnabled = !Self.hideSigns }
    }

    /// 换封面人物：色板换颜色，那位朝镜头看一眼。
    func showCover(_ seat: Int, animated: Bool = true) {
        cover = seat
        if animated { lounge?.greet(seat) }
    }
    /// 单独看某个人（个人主页、牌友介绍）；nil = 看全景。
    func focusLounge(_ seat: Int?) { lounge?.focus = seat }

    /// 四个人走到牌桌坐好。
    func goToTable(hand: Bool) async {
        if hand != handTable { setTable(hand: hand) }                // 这时牌桌不在画面里
        await lounge?.depart()
        leaveLobby()
    }

    func leaveLobby() {
        showcaseOn = false
        lounge?.close()
        for c in characters { c.setInterest(nil); c.lookTarget = nil }
        for (_, e) in signs { e.isEnabled = false }
    }

    private func hangSigns() async {
        guard signs.isEmpty else { return }
        let title = ModelEntity(), name = ModelEntity()
        if let t = await Self.stencil("cover_title") { Self.paint(title, t, color: Cover.all[2].type, height: 1.02) }
        title.position = [3.33, 1.93, -2.315]
        name.orientation = simd_quatf(angle: -.pi / 2, axis: [0, 1, 0])
        signs = [2: title, humanSeat: name]
        root.addChild(title); root.addChild(name)
        await setNameplate(Pref.nickname)
    }

    /// 个人主页墙上的大字：自己的昵称。
    func setNameplate(_ name: String) async {
        guard let sign = signs[humanSeat] else { return }
        let chars = Array(name)
        let lines = chars.count <= 2 ? [name] : [String(chars.prefix((chars.count + 1) / 2)), String(chars.dropFirst((chars.count + 1) / 2))]
        let font = UIFont.systemFont(ofSize: 300, weight: .black)
        let sizes = lines.map { ($0 as NSString).size(withAttributes: [.font: font]) }
        let w = max(200, sizes.map(\.width).max() ?? 200) + 40, lh: CGFloat = 310
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: w, height: lh * CGFloat(lines.count) + 40), format: f).image { _ in
            for (i, l) in lines.enumerated() {
                (l as NSString).draw(at: CGPoint(x: 20, y: CGFloat(i) * lh + 20 - (font.lineHeight - lh) / 2),
                                     withAttributes: [.font: font, .foregroundColor: UIColor.white, .strokeColor: UIColor.white, .strokeWidth: -5])
            }
        }
        guard let cg = img.cgImage, let tex = try? await TextureResource(image: cg, options: .init(semantic: .color)) else { return }
        let aspect = Float(w / img.size.height)
        let h = min(lines.count == 1 ? 0.62 : 0.95, 1.30 / aspect)
        Self.paint(sign, (tex, aspect), color: Cover.all[humanSeat].type, height: h)
        sign.position = [5.27, 1.72, -1.02]
    }

    private static func paint(_ e: ModelEntity, _ t: (TextureResource, Float), color: UIColor, height: Float) {
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: color, texture: .init(t.0))
        m.blending = .transparent(opacity: .init(scale: 1, texture: .init(t.0)))
        e.model = ModelComponent(mesh: .generatePlane(width: height * t.1, height: height), materials: [m])
    }
    private static func stencil(_ name: String) async -> (TextureResource, Float)? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "png") ?? Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "UI"),
              let t = try? await TextureResource(contentsOf: u, options: .init(semantic: .color)) else { return nil }
        return (t, Float(t.width) / Float(t.height))
    }
}
