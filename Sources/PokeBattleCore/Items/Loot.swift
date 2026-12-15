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
///    A set entry (food, fossils, Apricorns) picks one of its
///    items evenly.
public enum Loot {
    /// The share of wild wins that drop from the loot pool.
    public static let dropChance = 0.25

    /// One item in a loot pool, or a set of items one of which is picked
    /// evenly, and how often it's picked against the others.
    public struct Entry: Hashable, Sendable {
        /// The item, or the items one is picked from.
        public let names: [String]
        public let weight: Int

        public init(_ name: String, weight: Int) {
            self.init(oneOf: [name], weight: weight)
        }

        public init(oneOf names: [String], weight: Int) {
            self.names = names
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
        return pick(from: pool, roll: poolRoll)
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
            .map { Entry(oneOf: $0.names, weight: $0.weight) }
        return tier.entries + flavor
    }

    /// The item `roll` (0..<1) lands on: the entries laid end to end by
    /// weight, then a set's items evenly within its entry.
    public static func pick(from pool: [Entry], roll: Double) -> String? {
        let total = pool.reduce(0) { $0 + $1.weight }
        var position = roll * Double(total)
        for entry in pool where !entry.names.isEmpty {
            let weight = Double(entry.weight)
            if position < weight {
                let index = Int(position / weight * Double(entry.names.count))
                return entry.names[min(index, entry.names.count - 1)]
            }
            position -= weight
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
                Entry("antidote", weight: 8), Entry("leppa-berry", weight: 6), Entry("tiny-mushroom", weight: 4),
                Entry("pearl", weight: 2), Entry("tiny-bamboo-shoot", weight: 2),
                Entry(oneOf: Loot.lostItems, weight: 4), Entry(oneOf: Loot.cheapFood, weight: 6),
            ]
            case .middle: [
                Entry("super-potion", weight: 25), Entry("great-ball", weight: 22), Entry("sitrus-berry", weight: 20),
                Entry("full-heal", weight: 8), Entry("revive", weight: 6), Entry("ether", weight: 6),
                Entry("rage-candy-bar", weight: 4), Entry("lum-berry", weight: 4), Entry("leppa-berry", weight: 4),
                Entry("x-accuracy", weight: 3), Entry("dire-hit", weight: 3), Entry("guard-spec", weight: 2),
                Entry("sport-ball", weight: 3), Entry("friend-ball", weight: 2), Entry("revival-herb", weight: 2),
                Entry("pearl", weight: 4), Entry("stardust", weight: 4), Entry("big-mushroom", weight: 3),
                Entry(oneOf: Loot.shards, weight: 4), Entry(oneOf: Loot.finerLostItems, weight: 3),
                Entry(oneOf: Loot.food, weight: 4), Entry("strange-souvenir", weight: 1), Entry("relic-copper", weight: 1),
            ]
            case .late: [
                Entry("hyper-potion", weight: 25), Entry("ultra-ball", weight: 22), Entry("revive", weight: 12),
                Entry("x-attack", weight: 4), Entry("x-defense", weight: 4), Entry("x-speed", weight: 4),
                Entry("x-sp-atk", weight: 3), Entry("x-sp-def", weight: 3), Entry("x-accuracy", weight: 3),
                Entry("dire-hit", weight: 2), Entry("guard-spec", weight: 2), Entry("revival-herb", weight: 3),
                Entry("max-ether", weight: 4), Entry("elixir", weight: 3),
                Entry("nugget", weight: 4), Entry("big-pearl", weight: 4), Entry("star-piece", weight: 3),
                Entry("bottle-cap", weight: 2), Entry("big-bamboo-shoot", weight: 1), Entry("relic-silver", weight: 1),
                Entry(oneOf: ["galarica-cuff", "galarica-wreath"], weight: 1), Entry(oneOf: Loot.fineFood, weight: 2),
            ]
            case .top: [
                Entry("max-potion", weight: 22), Entry("full-restore", weight: 18), Entry("ultra-ball", weight: 15),
                Entry("max-revive", weight: 12), Entry("max-honey", weight: 4), Entry("max-elixir", weight: 4),
                Entry("max-ether", weight: 3), Entry("nugget", weight: 6), Entry("star-piece", weight: 6),
                Entry("big-nugget", weight: 3), Entry("comet-shard", weight: 2), Entry("gold-bottle-cap", weight: 1),
                Entry("gigantamix", weight: 1),
                Entry(oneOf: ["relic-vase", "relic-band", "relic-statue", "relic-crown"], weight: 1),
                Entry("relic-gold", weight: 1),
            ]
            }
        }
    }

    /// A treasure a type leans towards, or a set of them, in the tiers it
    /// drops in.
    struct TypeTreasure {
        let names: [String]
        let weight: Int
        let tiers: ClosedRange<Tier>

        init(_ name: String, weight: Int, tiers: ClosedRange<Tier>) {
            self.init(oneOf: [name], weight: weight, tiers: tiers)
        }

        init(oneOf names: [String], weight: Int, tiers: ClosedRange<Tier>) {
            self.names = names
            self.weight = weight
            self.tiers = tiers
        }
    }

    /// Every type leans towards its own Tera Shard early, its Gem in the
    /// middle and its Plate late (Normal has no Plate). Besides:
    /// - Water and Ice: Pearls, Heart Scales and Tropical Shells.
    /// - Grass, Bug and Poison: Mushrooms; Grass and Bug Apricorns; Bug
    ///   Honey; Grass and Ground Mulch.
    /// - Rock, Ground and Steel: Stardust, Rare Bones and Nuggets; Rock
    ///   fossils; Rock and Ground Galar's fossilized halves.
    /// - Flying: Pretty Feathers. Ghost: the Odd Keystone.
    static let typeTreasures: [String: [TypeTreasure]] = {
        let pearls = [
            TypeTreasure("pearl", weight: 6, tiers: .early ... .middle),
            TypeTreasure("big-pearl", weight: 6, tiers: .late ... .top),
            TypeTreasure("pearl-string", weight: 3, tiers: .top ... .top),
        ]
        let mushrooms = [
            TypeTreasure("tiny-mushroom", weight: 6, tiers: .early ... .early),
            TypeTreasure("big-mushroom", weight: 6, tiers: .middle ... .late),
            TypeTreasure("balm-mushroom", weight: 3, tiers: .top ... .top),
        ]
        let minerals = [
            TypeTreasure("stardust", weight: 6, tiers: .early ... .middle),
            TypeTreasure("rare-bone", weight: 4, tiers: .middle ... .late),
            TypeTreasure("nugget", weight: 4, tiers: .late ... .top),
        ]
        let sea = [
            TypeTreasure("heart-scale", weight: 3, tiers: .early ... .middle),
            TypeTreasure("tropical-shell", weight: 2, tiers: .middle ... .late),
        ]
        let apricorns = [TypeTreasure(oneOf: Loot.apricorns, weight: 3, tiers: .early ... .middle)]
        let mulch = [TypeTreasure(oneOf: Loot.mulch, weight: 2, tiers: .early ... .late)]
        let fossilized = [TypeTreasure(oneOf: Loot.fossilizedHalves, weight: 2, tiers: .middle ... .top)]
        let fossils = [TypeTreasure(oneOf: Loot.fossils, weight: 3, tiers: .late ... .top)]

        var treasures: [String: [TypeTreasure]] = [
            "water": pearls + sea, "ice": pearls + sea,
            "grass": mushrooms + apricorns + mulch,
            "bug": mushrooms + apricorns + [TypeTreasure("honey", weight: 3, tiers: .early ... .middle)],
            "poison": mushrooms,
            "rock": minerals + fossils + fossilized, "ground": minerals + mulch + fossilized, "steel": minerals,
            "flying": [TypeTreasure("pretty-wing", weight: 3, tiers: .early ... .middle)],
            "ghost": [TypeTreasure("odd-keystone", weight: 2, tiers: .late ... .top)],
        ]
        for type in Loot.types {
            var own = [
                TypeTreasure("\(type)-tera-shard", weight: 2, tiers: .early ... .middle),
                TypeTreasure("\(type)-gem", weight: 2, tiers: .middle ... .late),
            ]
            if let plate = Loot.plates[type] {
                own.append(TypeTreasure(plate, weight: 2, tiers: .late ... .top))
            }
            treasures[type, default: []] += own
        }
        return treasures
    }()
}

// MARK: - Treasure sets

extension Loot {
    /// The eighteen types, each with a Tera Shard and a Gem.
    static let types = [
        "normal", "fire", "water", "electric", "grass", "ice", "fighting", "poison", "ground",
        "flying", "psychic", "bug", "rock", "ghost", "dragon", "dark", "steel", "fairy",
    ]

    /// Arceus's Plates by type.
    static let plates = [
        "fire": "flame-plate", "water": "splash-plate", "electric": "zap-plate", "grass": "meadow-plate",
        "ice": "icicle-plate", "fighting": "fist-plate", "poison": "toxic-plate", "ground": "earth-plate",
        "flying": "sky-plate", "psychic": "mind-plate", "bug": "insect-plate", "rock": "stone-plate",
        "ghost": "spooky-plate", "dragon": "draco-plate", "dark": "dread-plate", "steel": "iron-plate",
        "fairy": "pixie-plate",
    ]

    /// Sun and Moon's lost items, the cheaper ones.
    static let lostItems = ["stretchy-spring", "chalky-stone", "marble", "lone-earring", "beach-glass"]
    /// Sun and Moon's lost items, the dearer ones.
    static let finerLostItems = ["gold-leaf", "silver-leaf", "polished-mud-ball", "tropical-shell"]
    static let shards = ["red-shard", "blue-shard", "yellow-shard", "green-shard"]
    static let apricorns = [
        "red-apricorn", "blue-apricorn", "yellow-apricorn", "green-apricorn", "pink-apricorn", "white-apricorn",
        "black-apricorn",
    ]
    static let mulch = [
        "growth-mulch", "damp-mulch", "stable-mulch", "gooey-mulch", "rich-mulch", "surprise-mulch", "boost-mulch",
        "amaze-mulch",
    ]
    static let fossils = [
        "helix-fossil", "dome-fossil", "old-amber", "root-fossil", "claw-fossil", "skull-fossil", "armor-fossil",
        "cover-fossil", "plume-fossil", "jaw-fossil", "sail-fossil",
    ]
    static let fossilizedHalves = ["fossilized-bird", "fossilized-fish", "fossilized-drake", "fossilized-dino"]

    /// Cooking ingredients, from Sword and Shield's curry and Scarlet and
    /// Violet's sandwiches, by price.
    static let cheapFood = [
        "bread", "pasta", "fried-food", "instant-noodles", "precooked-burger", "mayonnaise", "ketchup",
        "mustard", "salt", "pepper", "jam", "lettuce", "tomato", "cherry-tomatoes", "cucumber", "pickle",
        "onion", "bacon", "chorizo", "egg", "potato-salad", "cheese", "banana", "strawberry", "apple",
    ]
    static let food = [
        "sausages", "bobs-food-tin", "bachs-food-tin", "tin-of-beans", "mixed-mushrooms", "brittle-bones",
        "pack-of-potatoes", "pungent-root", "salad-mix", "spice-mix", "fresh-cream", "packaged-curry",
        "coconut-milk", "butter", "peanut-butter", "chili-sauce", "whipped-cream", "cream-cheese",
        "marmalade", "olive-oil", "vinegar", "red-onion", "green-bell-pepper", "red-bell-pepper",
        "yellow-bell-pepper", "avocado", "ham", "prosciutto", "herbed-sausage", "hamburger", "smoked-fillet",
        "fried-fillet", "potato-tortilla", "tofu", "rice", "noodles", "kiwi", "pineapple", "jalapeno",
        "horseradish", "curry-powder", "wasabi", "watercress", "basil",
    ]
    static let fineFood = [
        "large-leek", "fancy-apple", "boiled-egg", "fruit-bunch", "moomoo-cheese",
    ]
}
