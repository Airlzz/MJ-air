import Foundation

/// 花色。顺序按国内习惯“万、条、筒”。
public enum Suit: Int, Codable, Sendable, CaseIterable, Hashable {
    case wan = 0      // 万子（萬）
    case tiao = 1     // 条子（索）
    case tong = 2     // 筒子（饼）
    case wind = 3     // 风牌 东南西北
    case dragon = 4   // 箭牌 中发白
    case flower = 5   // 花牌 春夏秋冬梅兰竹菊

    public var isNumbered: Bool { self == .wan || self == .tiao || self == .tong }

    public var name: String {
        switch self {
        case .wan: return "万"
        case .tiao: return "条"
        case .tong: return "筒"
        case .wind: return "风"
        case .dragon: return "箭"
        case .flower: return "花"
        }
    }
}

/// 牌的种类（不区分同种牌的四张）。
/// 编号：0-8 一至九万，9-17 一至九条，18-26 一至九筒，27-30 东南西北，31-33 中发白，34-41 春夏秋冬梅兰竹菊。
public struct TileKind: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let index: Int

    public init(_ index: Int) {
        precondition(index >= 0 && index <= TileKind.count, "非法牌编号 \(index)")
        self.index = index
    }

    public init(_ suit: Suit, _ rank: Int) {
        switch suit {
        case .wan: self.init(rank - 1)
        case .tiao: self.init(9 + rank - 1)
        case .tong: self.init(18 + rank - 1)
        case .wind: self.init(27 + rank - 1)
        case .dragon: self.init(31 + rank - 1)
        case .flower: self.init(34 + rank - 1)
        }
    }

    public static let count = 42
    /// 联机时别人扣着的牌：只知道有这么一张，不知道是什么。
    public static let hidden = TileKind(count)
    public var isHidden: Bool { index == TileKind.count }
    /// 不含花牌的种类数（计算向听、胡牌用）。
    public static let playableCount = 34

    public var suit: Suit {
        switch index {
        case 0..<9: return .wan
        case 9..<18: return .tiao
        case 18..<27: return .tong
        case 27..<31: return .wind
        case 31..<34: return .dragon
        default: return .flower
        }
    }

    /// 数牌 1-9；风 1-4（东南西北）；箭 1-3（中发白）；花 1-8。
    public var rank: Int {
        switch suit {
        case .wan: return index + 1
        case .tiao: return index - 9 + 1
        case .tong: return index - 18 + 1
        case .wind: return index - 27 + 1
        case .dragon: return index - 31 + 1
        case .flower: return index - 34 + 1
        }
    }

    public var isNumbered: Bool { suit.isNumbered }
    public var isHonor: Bool { suit == .wind || suit == .dragon }
    public var isFlower: Bool { suit == .flower }
    public var isTerminal: Bool { isNumbered && (rank == 1 || rank == 9) }
    public var isTerminalOrHonor: Bool { isTerminal || isHonor }
    public var isGreen: Bool {
        // 绿一色用：23468 条 + 发
        if suit == .tiao { return [2, 3, 4, 6, 8].contains(rank) }
        return self == .green
    }

    public static func < (lhs: TileKind, rhs: TileKind) -> Bool { lhs.index < rhs.index }

    // 常用字牌
    public static let east = TileKind(.wind, 1)
    public static let south = TileKind(.wind, 2)
    public static let west = TileKind(.wind, 3)
    public static let north = TileKind(.wind, 4)
    public static let red = TileKind(.dragon, 1)    // 红中
    public static let green = TileKind(.dragon, 2)  // 发财
    public static let white = TileKind(.dragon, 3)  // 白板

    public static let allPlayable: [TileKind] = (0..<34).map(TileKind.init)
    public static let terminalsAndHonors: [TileKind] =
        [0, 8, 9, 17, 18, 26, 27, 28, 29, 30, 31, 32, 33].map(TileKind.init)

    private static let numerals = ["一", "二", "三", "四", "五", "六", "七", "八", "九"]
    private static let windNames = ["东风", "南风", "西风", "北风"]
    private static let dragonNames = ["红中", "发财", "白板"]
    private static let flowerNames = ["春", "夏", "秋", "冬", "梅", "兰", "竹", "菊"]

    /// 普通话报牌名，例如“三万”“七筒”“幺鸡”。
    public var name: String {
        switch suit {
        case .wan: return Self.numerals[rank - 1] + "万"
        case .tiao: return rank == 1 ? "幺鸡" : Self.numerals[rank - 1] + "条"
        case .tong: return Self.numerals[rank - 1] + "筒"
        case .wind: return Self.windNames[rank - 1]
        case .dragon: return Self.dragonNames[rank - 1]
        case .flower: return isHidden ? "" : Self.flowerNames[rank - 1]
        }
    }

    /// 粤语报牌名（广东/港式玩法用），例如“三萬”“七筒”“一索”。
    public var cantoneseName: String {
        let nums = ["一", "二", "三", "四", "五", "六", "七", "八", "九"]
        switch suit {
        case .wan: return nums[rank - 1] + "萬"
        case .tiao: return nums[rank - 1] + "索"
        case .tong: return nums[rank - 1] + "筒"
        case .wind: return ["東", "南", "西", "北"][rank - 1]
        case .dragon: return ["紅中", "發財", "白板"][rank - 1]
        case .flower: return Self.flowerNames[rank - 1]
        }
    }

    /// 简写，例如 3m 5s 7p 1z。调试与测试用。
    public var code: String {
        switch suit {
        case .wan: return "\(rank)m"
        case .tiao: return "\(rank)s"
        case .tong: return "\(rank)p"
        case .wind: return "\(rank)z"
        case .dragon: return "\(rank + 4)z"
        case .flower: return "\(rank)f"
        }
    }

    public var description: String { code }

    /// 下一张（翻鬼、指示牌用）：数牌 9→1 循环，风 北→东，箭 白→中。
    public var successor: TileKind {
        switch suit {
        case .wan, .tiao, .tong:
            return TileKind(suit, rank == 9 ? 1 : rank + 1)
        case .wind: return TileKind(.wind, rank == 4 ? 1 : rank + 1)
        case .dragon: return TileKind(.dragon, rank == 3 ? 1 : rank + 1)
        case .flower: return self
        }
    }

    /// 解析简写串，例如 "123m456p789s11z"（z: 1-4 东南西北，5-7 中发白）。
    public static func parse(_ text: String) -> [TileKind] {
        var result: [TileKind] = []
        var pending: [Int] = []
        for ch in text {
            if let d = ch.wholeNumberValue {
                pending.append(d)
            } else {
                for d in pending {
                    switch ch {
                    case "m": result.append(TileKind(.wan, d))
                    case "s": result.append(TileKind(.tiao, d))
                    case "p": result.append(TileKind(.tong, d))
                    case "z": result.append(d <= 4 ? TileKind(.wind, d) : TileKind(.dragon, d - 4))
                    case "f": result.append(TileKind(.flower, d))
                    default: break
                    }
                }
                pending.removeAll()
            }
        }
        return result
    }
}

/// 一张实体牌：同种牌有四张，用 id 区分，3D 场景靠 id 找到对应的那块牌。
public struct Tile: Hashable, Codable, Sendable, Identifiable, CustomStringConvertible {
    public let id: Int
    public let kind: TileKind

    public init(id: Int, kind: TileKind) {
        self.id = id
        self.kind = kind
    }

    public var description: String { kind.code }
}

public extension Array where Element == Tile {
    var kinds: [TileKind] { map(\.kind) }

    func sortedForHand(wildcard: TileKind? = nil) -> [Tile] {
        sorted { a, b in
            // 癞子/鬼牌排最左边，方便看
            if let w = wildcard {
                if a.kind == w && b.kind != w { return true }
                if b.kind == w && a.kind != w { return false }
            }
            if a.kind != b.kind { return a.kind < b.kind }
            return a.id < b.id
        }
    }
}

/// 34 格计数表，计算向听/胡牌时用。
public struct TileCounts: Hashable, Sendable {
    public var c: [Int]

    public init() { c = Array(repeating: 0, count: TileKind.playableCount) }

    public init<S: Sequence>(_ kinds: S) where S.Element == TileKind {
        self.init()
        for k in kinds where !k.isFlower { c[k.index] += 1 }
    }

    public subscript(_ k: TileKind) -> Int {
        get { c[k.index] }
        set { c[k.index] = newValue }
    }

    public var total: Int { c.reduce(0, +) }
}
