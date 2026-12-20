import Foundation

/// 可复现的随机数（SplitMix64）。同一种子洗出同一副牌，联网时服务器下发种子即可校验。
public struct SeededRandom: RandomNumberGenerator, Sendable, Codable {
    public var state: UInt64

    public init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    public mutating func dice() -> Int { Int(next() % 6) + 1 }
}

/// 牌墙。tiles 按“实体位置”排列：第 i 张在第 i/2 墩，i%2==0 是上层。
/// 正常摸牌从头往后（先上后下），杠后补牌从尾部倒着摸（也是先上后下）。
public struct Wall: Sendable {
    public private(set) var tiles: [Tile]
    public private(set) var taken: [Bool]
    public let reserved: Int
    private var frontPtr = 0
    private var backOrder: [Int]
    private var backPtr = 0

    public init(tiles: [Tile], reserved: Int = 0) {
        self.tiles = tiles
        self.taken = Array(repeating: false, count: tiles.count)
        self.reserved = reserved
        let stacks = (tiles.count + 1) / 2
        var order: [Int] = []
        for s in stride(from: stacks - 1, through: 0, by: -1) {
            if s * 2 < tiles.count { order.append(s * 2) }
            if s * 2 + 1 < tiles.count { order.append(s * 2 + 1) }
        }
        backOrder = order
    }

    public var totalCount: Int { tiles.count }
    public var takenCount: Int { taken.filter { $0 }.count }
    /// 还能摸的张数（扣除留牌）。
    public var remaining: Int { max(0, tiles.count - takenCount - reserved) }

    public mutating func drawFront() -> (tile: Tile, index: Int)? {
        guard remaining > 0 else { return nil }
        while frontPtr < tiles.count && taken[frontPtr] { frontPtr += 1 }
        guard frontPtr < tiles.count else { return nil }
        taken[frontPtr] = true
        return (tiles[frontPtr], frontPtr)
    }

    public mutating func drawBack() -> (tile: Tile, index: Int)? {
        guard remaining > 0 else { return nil }
        while backPtr < backOrder.count && taken[backOrder[backPtr]] { backPtr += 1 }
        guard backPtr < backOrder.count else { return nil }
        let idx = backOrder[backPtr]
        taken[idx] = true
        return (tiles[idx], idx)
    }

    /// 胡牌后翻马/抓码：不受留牌限制，从前面继续翻。
    public mutating func revealForHorses(_ n: Int) -> [Tile] {
        var out: [Tile] = []
        var p = frontPtr
        while out.count < n && p < tiles.count {
            if !taken[p] {
                taken[p] = true
                out.append(tiles[p])
            }
            p += 1
        }
        return out
    }

    public func index(of tileID: Int) -> Int? { tiles.firstIndex { $0.id == tileID } }
}
