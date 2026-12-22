// swift-tools-version: 6.0
// 联机服务器：RoomKit 是房间和牌局逻辑（不碰网络，可以直接测试），mahjong-server 负责收发。
import PackageDescription
let package = Package(
    name: "MahjongServer",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../MahjongCore")],
    targets: [
        .target(name: "RoomKit", dependencies: ["MahjongCore"]),
        .executableTarget(name: "mahjong-server", dependencies: ["RoomKit", "MahjongCore"]),
        .testTarget(name: "RoomKitTests", dependencies: ["RoomKit", "MahjongCore"]),
    ],
    swiftLanguageModes: [.v5]
)
