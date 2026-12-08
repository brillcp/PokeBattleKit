import Foundation

/// The items one trainer carries into a battle, by PokeAPI name.
///
/// A bag holds any number of each item, but only items the engine
/// supports (``BattleItem/all``); the initializer drops the rest.
///
/// A battle works on its own copy in ``BattleState``: using an item takes
/// it out of that copy only, so the bag a player keeps between battles is
/// never used up.
public struct BattleBag: Sendable, Codable, Hashable {
    public static let empty = BattleBag()

    /// Count per item name; only positive counts are stored.
    public private(set) var counts: [String: Int]

    /// A bag with `counts`, keeping only supported items with a positive
    /// count.
    public init(_ counts: [String: Int] = [:]) {
        self.counts = counts.filter { BattleItem.names.contains($0.key) && $0.value > 0 }
    }

    /// Every item in all.
    public var totalCount: Int { counts.values.reduce(0, +) }
    public var isEmpty: Bool { counts.isEmpty }

    /// Names of the items in the bag, sorted.
    public var itemNames: [String] { counts.keys.sorted() }

    /// The supported items in the bag, sorted by name.
    public var items: [BattleItem] { itemNames.compactMap(BattleItem.named) }

    public func count(of name: String) -> Int { counts[name] ?? 0 }

    /// Whether `name` can go in the bag: whether the engine supports it.
    public func canAdd(_ name: String) -> Bool {
        BattleItem.names.contains(name)
    }

    /// Adds one `name`. Returns `false`, changing nothing, for an item the
    /// engine doesn't support.
    @discardableResult
    public mutating func add(_ name: String) -> Bool {
        guard canAdd(name) else { return false }
        counts[name, default: 0] += 1
        return true
    }

    /// Takes one `name` out. Returns `false` if there was none.
    @discardableResult
    public mutating func remove(_ name: String) -> Bool {
        let current = count(of: name)
        guard current > 0 else { return false }
        counts[name] = current > 1 ? current - 1 : nil
        return true
    }
}
