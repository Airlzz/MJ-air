import UIKit
import RealityKit
import MahjongCore

/// 牌面贴图。由 Tools/make_tiles.py 照实物牌画好（魏碑刻字 + 凹槽法线），这里只负责读取。
enum TileFaceRenderer {
    static func fileName(_ k: TileKind) -> String {
        let s: String
        switch k.suit {
        case .wan: s = "wan"
        case .tiao: s = "tiao"
        case .tong: s = "tong"
        case .wind: s = "wind"
        case .dragon: s = "dragon"
        case .flower: s = "flower"
        }
        return "t_\(s)\(k.rank)"
    }

    static func url(_ name: String, _ ext: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: ext) ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Tiles")
    }

    /// 界面上用的小牌图（结算面板、吃牌选项）。
    @MainActor private static var uiCache: [Int: UIImage] = [:]
    @MainActor static func uiImage(_ kind: TileKind) -> UIImage {
        if let img = uiCache[kind.index] { return img }
        let img = url(fileName(kind), "jpg").flatMap { UIImage(contentsOfFile: $0.path) } ?? UIImage()
        uiCache[kind.index] = img
        return img
    }

    static func font(_ size: CGFloat) -> UIFont {
        for name in ["STKaiti", "KaitiSC-Black", "STSongti-SC-Black", "HiraMinProN-W6", "STSongti-SC-Bold", "PingFangSC-Semibold"] {
            if let f = UIFont(name: name, size: size) { return f }
        }
        return UIFont.systemFont(ofSize: size, weight: .heavy)
    }

    static func drawText(_ s: String, center: CGPoint, size: CGFloat, color: UIColor, cg: CGContext) {
        let str = NSAttributedString(string: s, attributes: [.font: font(size), .foregroundColor: color])
        let b = str.boundingRect(with: CGSize(width: 1000, height: 1000), options: [.usesLineFragmentOrigin], context: nil)
        UIGraphicsPushContext(cg)
        str.draw(at: CGPoint(x: center.x - b.width / 2, y: center.y - b.height / 2))
        UIGraphicsPopContext()
    }
}
