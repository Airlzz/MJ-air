// swift-tools-version: 6.0
// 麻将规则引擎：纯 Swift、无 UI 依赖、确定性（同一种子 + 同一串操作 = 同一结果），
// 以后联网时服务器可以直接复用这一个包做权威判定。
import PackageDescription

let package = Package(
    name: "MahjongCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "MahjongCore", targets: ["MahjongCore"]),
    ],
    targets: [
        .target(name: "MahjongCore"),
        .testTarget(name: "MahjongCoreTests", dependencies: ["MahjongCore"]),
    ],
    swiftLanguageModes: [.v5]
)
