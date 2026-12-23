// swift-tools-version: 6.0
// 联机服务器。RoomKit 是房间和牌局逻辑（不碰网络，可以直接测试）。
// mahjong-server：局域网版，只能在 Mac 上跑。mahjong-cloud：公网版，加密，Linux 和 Mac 都能跑。
import PackageDescription

var targets: [Target] = [
    .target(name: "RoomKit", dependencies: ["MahjongCore"]),
    .executableTarget(name: "mahjong-cloud", dependencies: [
        "RoomKit", "MahjongCore",
        .product(name: "NIOCore", package: "swift-nio"), .product(name: "NIOPosix", package: "swift-nio"),
        .product(name: "NIOHTTP1", package: "swift-nio"), .product(name: "NIOWebSocket", package: "swift-nio"),
        .product(name: "NIOSSL", package: "swift-nio-ssl"),
    ]),
    .testTarget(name: "RoomKitTests", dependencies: ["RoomKit", "MahjongCore"]),
]
#if os(macOS)
targets.append(.executableTarget(name: "mahjong-server", dependencies: ["RoomKit", "MahjongCore"]))
#endif

let package = Package(
    name: "MahjongServer",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "../MahjongCore"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.70.0"),
        .package(url: "https://github.com/apple/swift-nio-ssl.git", from: "2.27.0"),
    ],
    targets: targets,
    swiftLanguageModes: [.v5]
)
