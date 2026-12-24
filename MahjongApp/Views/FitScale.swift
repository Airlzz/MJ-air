import SwiftUI

/// 界面按 852×393 的手机横屏设计。更大的屏幕（Pro Max、iPad、折叠屏展开）整体放大，更小的整体缩小，
/// 各处的字号、间距不用再分别适配。
struct FitScale<Content: View>: View {
    @ViewBuilder var content: Content

    static func factor(_ size: CGSize) -> CGFloat {
        guard size.width > 1, size.height > 1 else { return 1 }
        return min(1.9, max(0.72, min(size.width / 760, size.height / 372)))
    }

    var body: some View {
        GeometryReader { g in
            let k = Self.factor(g.size)
            // 没有刘海的设备安全边距是 0，自己留一点，按钮不贴边
            let left = max(0, 22 - g.safeAreaInsets.leading / k), right = max(0, 22 - g.safeAreaInsets.trailing / k)
            content
                .geometryGroup()
                .padding(.leading, left).padding(.trailing, right)
                .frame(width: g.size.width / k, height: g.size.height / k)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                // 缩放是适配屏幕用的，不参与任何动画；不然面板一打开会先按错的大小画，再“长”到对的大小
                .animation(nil, value: k)
        }
        .ignoresSafeArea(.keyboard)
    }
}
