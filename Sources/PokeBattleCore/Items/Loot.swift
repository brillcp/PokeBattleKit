import Foundation

/// What a beaten wild Pokémon drops, decided here rather than by PokeAPI,
/// so the economy stays in numbers this package controls.
///
/// 1. An item it was holding in the games (``HeldItem``, PokeAPI's
///    `held_items`) drops at its own chance, if it can drop at all
///    (``canDrop(_:)``).
/// 2. Otherwise, ``dropChance`` of wins (every win over a legendary or
///    mythical) drop one item from the loot pool for the opponent's level:
///    cheap items and Poké Balls early, better heals, balls and treasures
///    later. Its types add their own treasures (``pool(level:types:)``).
public enum Loot {
    /// The share of wild wins that drop from the loot pool.
    public static let dropChance = 0.25

    /// One item in a loot pool, and how often it's picked against the
    /// others.
    public struct Entry: Hashable, Sendable {
        public let name: String
        public let weight: Int

        public init(_ name: String, weight: Int) {
            self.name = name
            self.weight = weight
        }
    }

    /// Whether `itemName` can drop: an item a battle can use, or a
    /// ``Treasure`` to sell.
    public static func canDrop(_ itemName: String) -> Bool {
        BattleItem.named(itemName) != nil || Treasure.price(of: itemName) != nil
    }

    /// The drop for beating a wild Pokémon at `level` with `types`, holding
    /// `heldItems` in the games, for given rolls: `heldRoll` (0..<100) for
    /// a held item, `chanceRoll` (0..<1) for whether the pool drops, and
    /// `poolRoll` (0..<1) for which of its items. `nil` for none.
    public static func drop(
        heldItems: [HeldItem],
        level: Int,
        types: [String],
        isLegendary: Bool,
        heldRoll: Int,
        chanceRoll: Double,
        poolRoll: Double
    ) -> String? {
        if let held = ItemDrop.drop(from: heldItems.filter { canDrop($0.name) }, roll: heldRoll) {
            return held
        }
        guard isLegendary || chanceRoll < dropChance else { return nil }
        let pool = pool(level: isLegendary ? max(level, Tier.legendaryLevel) : level, types: types)
        let total = pool.reduce(0) { $0 + $1.weight }
        return pick(from: pool, roll: Int(poolRoll * Double(total)))
    }

    /// ``drop(heldItems:level:types:isLegendary:heldRoll:chanceRoll:poolRoll:)``
    /// with random rolls.
    public static func roll(
        heldItems: [HeldItem],
        level: Int,
        types: [String],
        isLegendary: Bool,
        using generator: inout some RandomNumberGenerator
    ) -> String? {
        drop(
            heldItems: heldItems,
            level: level,
            types: types,
            isLegendary: isLegendary,
            heldRoll: Int.random(in: 0..<100, using: &generator),
            chanceRoll: Double.random(in: 0..<1, using: &generator),
            poolRoll: Double.random(in: 0..<1, using: &generator)
        )
    }

    /// ``roll(heldItems:level:types:isLegendary:using:)`` with the system
    /// generator.
    public static func roll(heldItems: [HeldItem], level: Int, types: [String], isLegendary: Bool) -> String? {
        var generator = SystemRandomNumberGenerator()
        return roll(heldItems: heldItems, level: level, types: types, isLegendary: isLegendary, using: &generator)
    }

    /// The loot pool for an opponent at `level`: its tier's items, plus
    /// the treasures its `types` lean towards at that tier.
    public static func pool(level: Int, types: [String]) -> [Entry] {
        let tier = Tier(level: level)
        let flavor = types.flatMap { typeTreasures[$0] ?? [] }
            .filter { $0.tiers.contains(tier) }
            .map { Entry($0.name, weight: $0.weight) }
        return tier.entries + flavor
    }

    /// The entry `roll` (0..<total weight) lands on, in order.
    public static func pick(from pool: [Entry], roll: Int) -> String? {
        var threshold = 0
        for entry in pool {
            threshold += entry.weight
            if roll < threshold { return entry.name }
        }
        return nil
    }
}

// MARK: - Tiers

extension Loot {
    /// The loot tiers by opponent level.
    enum Tier: Int, Comparable, CaseIterable {
        /// Levels 1–15: first-stage Pokémon.
        case early
        /// Levels 16–30: middle evolutions.
        case middle
        /// Levels 31–45: final evolutions.
        case late
        /// Level 46 and up, and every legendary or mythical.
        case top

        /// A legendary or mythical always drops from the top tier.
        static let legendaryLevel = 46

        init(level: Int) {
            switch level {
            case ..<16: self = .early
            case 16...30: self = .middle
            case 31...45: self = .late
            default: self = .top
            }
        }

        static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }

        var entries: [Entry] {
            switch self {
            case .early: [
                Entry("oran-berry", weight: 30), Entry("potion", weight: 30), Entry("poke-ball", weight: 25),
                Entry("pecha-berry", weight: 8), Entry("cheri-berry", weight: 8), Entry("rawst-berry", weight: 8),
                Entry("antidote", weight: 8), Entry("tiny-mushroom", weight: 4), Entry("pearl", weight: 2),
            ]
            case .middle: [
                Entry("super-potion", weight: 25), Entry("great-ball", weight: 22), Entry("sitrus-berry", weight: 20),
                Entry("full-heal", weight: 8), Entry("revive", weight: 6), Entry("lum-berry", weight: 4),
                Entry("pearl", weight: 4), Entry("stardust", weight: 4), Entry("big-mushroom", weight: 3),
            ]
            case .late: [
                Entry("hyper-potion", weight: 25), Entry("ultra-ball", weight: 22), Entry("revive", weight: 12),
                Entry("x-attack", weight: 4), Entry("x-defense", weight: 4), Entry("x-speed", weight: 4),
                Entry("x-sp-atk", weight: 3), Entry("x-sp-def", weight: 3),
                Entry("nugget", weight: 4), Entry("big-pearl", weight: 4), Entry("star-piece", weight: 3),
            ]
            case .top: [
                Entry("max-potion", weight: 22), Entry("full-restore", weight: 18), Entry("ultra-ball", weight: 15),
                Entry("max-revive", weight: 12), Entry("nugget", weight: 6), Entry("star-piece", weight: 6),
                Entry("big-nugget", weight: 3), Entry("comet-shard", weight: 2), Entry("relic-gold", weight: 1),
            ]
            }
        }
    }

    /// A treasure a type leans towards, in the tiers it drops in.
    struct TypeTreasure {
        let name: String
        let weight: Int
        let tiers: ClosedRange<Tier>
    }

    /// Water and Ice lean towards Pearls; Grass, Bug and Poison towards
    /// Mushrooms; Rock, Ground and Steel towards Stardust, Rare Bones and
    /// Nuggets.
    static let typeTreasures: [String: [TypeTreasure]] = {
        let pearls = [
            TypeTreasure(name: "pearl", weight: 6, tiers: .early ... .middle),
            TypeTreasure(name: "big-pearl", weight: 6, tiers: .late ... .top),
            TypeTreasure(name: "pearl-string", weight: 3, tiers: .top ... .top),
        ]
        let mushrooms = [
            TypeTreasure(name: "tiny-mushroom", weight: 6, tiers: .early ... .early),
            TypeTreasure(name: "big-mushroom", weight: 6, tiers: .middle ... .late),
            TypeTreasure(name: "balm-mushroom", weight: 3, tiers: .top ... .top),
        ]
        let minerals = [
            TypeTreasure(name: "stardust", weight: 6, tiers: .early ... .middle),
            TypeTreasure(name: "rare-bone", weight: 4, tiers: .middle ... .late),
            TypeTreasure(name: "nugget", weight: 4, tiers: .late ... .top),
        ]
        return [
            "water": pearls, "ice": pearls,
            "grass": mushrooms, "bug": mushrooms, "poison": mushrooms,
            "rock": minerals, "ground": minerals, "steel": minerals,
        ]
    }()
}
