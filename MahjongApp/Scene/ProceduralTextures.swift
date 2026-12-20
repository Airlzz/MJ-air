import UIKit
import RealityKit

/// 运行时生成的小贴图（中控台方位字等）。房间贴图由 Tools/room 烘焙。
enum ProceduralTextures {

    // MARK: 文字贴图（名牌、牌桌中控的方位字）

    static func label(_ text: String, size: CGSize, fontSize: CGFloat, color: UIColor, background: UIColor) -> CGImage {
        let r = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 2; return f }())
        let img = r.image { ctx in
            background.setFill()
            ctx.cgContext.fill(CGRect(origin: .zero, size: size))
            TileFaceRenderer.drawText(text, center: CGPoint(x: size.width / 2, y: size.height / 2), size: fontSize,
                                      color: color, cg: ctx.cgContext)
        }
        return img.cgImage!
    }

    @MainActor
    static func texture(_ image: CGImage, semantic: TextureResource.Semantic = .color) -> TextureResource? {
        try? TextureResource(image: image, options: .init(semantic: semantic))
    }
}
