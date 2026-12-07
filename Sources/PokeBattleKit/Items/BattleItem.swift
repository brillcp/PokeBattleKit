import Foundation

/// An item a trainer can use from the bag during a battle, instead of a
/// move.
///
/// PokeAPI describes items only in prose (`effect_entries`), so what each
/// item does is defined here, keyed by its PokeAPI name ("hyper-potion").
/// ``all`` is the full list the engine supports; any other item has no
/// battle effect. Using an item takes the user's turn and happens before
/// any move that round (see ``BattleEngine``).
///
/// Amounts follow the Gen VII+ games. Fixed heals are scaled up with the
/// battle's longer HP bars (see ``healAmount(for:)``), so a Potion restores
/// the same share of the bar it would in the games.
public struct BattleItem: Sendable, Hashable, Codable {

    /// How much HP an item restores.
    public enum Healing: Sendable, Hashable, Codable {
        /// A fixed amount of real-game HP, scaled to the battle's HP bar.
        case hp(Int)
        /// All the way to full.
        case full
    }

    /// A stat stage change the item gives its user.
    public struct StatBoost: Sendable, Hashable, Codable {
        /// PokeAPI stat name ("attack", "special-defense", ...).
        public let stat: String
        public let stages: Int

        public init(stat: String, stages: Int) {
            self.stat = stat
            self.stages = stages
        }
    }

    /// PokeAPI name, also the item's identity.
    public let name: String
    public let healing: Healing?
    /// Statuses the item removes.
    public let cures: Set<Status>
    public let statBoosts: [StatBoost]

    public init(name: String, healing: Healing? = nil, cures: Set<Status> = [], statBoosts: [StatBoost] = []) {
        self.name = name
        self.healing = healing
        self.cures = cures
        self.statBoosts = statBoosts
    }

    /// HP this item would restore to `combatant` right now: the item's
    /// real-game amount scaled by how much bigger the battle HP bar is
    /// (``Combatant/maxHP`` over ``Combatant/baseMaxHP``), capped at the
    /// missing HP. 0 for items that don't heal.
    public func healAmount(for combatant: Combatant) -> Int {
        let missing = max(0, combatant.maxHP - combatant.currentHP)
        switch healing {
        case .none:
            return 0
        case .full:
            return missing
        case .hp(let amount):
            let scale = Double(combatant.maxHP) / Double(max(1, combatant.baseMaxHP))
            return min(missing, Int((Double(amount) * scale).rounded()))
        }
    }

    /// Whether this item would do anything for `combatant`: restore HP,
    /// cure its status, or raise a stat that isn't at +6 yet.
    public func hasEffect(on combatant: Combatant) -> Bool {
        if healAmount(for: combatant) > 0 { return true }
        if cures.contains(combatant.status) { return true }
        return statBoosts.contains { combatant.stage(for: $0.stat) < 6 }
    }
}

// MARK: - Catalogue

public extension BattleItem {
    /// Every item the engine supports.
    static let all: [BattleItem] = healingItems + statusCures + statBoostItems

    /// The supported item with this PokeAPI name, if any.
    static func named(_ name: String) -> BattleItem? {
        byName[name]
    }

    /// PokeAPI names of every supported item.
    static let names: Set<String> = Set(all.map(\.name))
}

// MARK: - Private

private extension BattleItem {
    static let anyStatus: Set<Status> = [.paralysis, .burn, .poison, .sleep, .freeze]

    static let byName: [String: BattleItem] = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })

    static let healingItems: [BattleItem] = [
        BattleItem(name: "potion", healing: .hp(20)),
        BattleItem(name: "berry-juice", healing: .hp(20)),
        BattleItem(name: "sweet-heart", healing: .hp(20)),
        BattleItem(name: "fresh-water", healing: .hp(30)),
        BattleItem(name: "soda-pop", healing: .hp(50)),
        BattleItem(name: "super-potion", healing: .hp(60)),
        BattleItem(name: "energy-powder", healing: .hp(60)),
        BattleItem(name: "lemonade", healing: .hp(70)),
        BattleItem(name: "moomoo-milk", healing: .hp(100)),
        BattleItem(name: "hyper-potion", healing: .hp(120)),
        BattleItem(name: "energy-root", healing: .hp(120)),
        BattleItem(name: "max-potion", healing: .full),
        BattleItem(name: "full-restore", healing: .full, cures: anyStatus),
    ]

    static let statusCures: [BattleItem] = [
        BattleItem(name: "antidote", cures: [.poison]),
        BattleItem(name: "pecha-berry", cures: [.poison]),
        BattleItem(name: "burn-heal", cures: [.burn]),
        BattleItem(name: "rawst-berry", cures: [.burn]),
        BattleItem(name: "ice-heal", cures: [.freeze]),
        BattleItem(name: "aspear-berry", cures: [.freeze]),
        BattleItem(name: "awakening", cures: [.sleep]),
        BattleItem(name: "chesto-berry", cures: [.sleep]),
        BattleItem(name: "paralyze-heal", cures: [.paralysis]),
        BattleItem(name: "cheri-berry", cures: [.paralysis]),
        BattleItem(name: "full-heal", cures: anyStatus),
        BattleItem(name: "heal-powder", cures: anyStatus),
        BattleItem(name: "lum-berry", cures: anyStatus),
        BattleItem(name: "lava-cookie", cures: anyStatus),
        BattleItem(name: "old-gateau", cures: anyStatus),
        BattleItem(name: "casteliacone", cures: anyStatus),
        BattleItem(name: "lumiose-galette", cures: anyStatus),
        BattleItem(name: "shalour-sable", cures: anyStatus),
        BattleItem(name: "big-malasada", cures: anyStatus),
        BattleItem(name: "pewter-crunchies", cures: anyStatus),
    ]

    static let statBoostItems: [BattleItem] = [
        BattleItem(name: "x-attack", statBoosts: [StatBoost(stat: "attack", stages: 2)]),
        BattleItem(name: "x-defense", statBoosts: [StatBoost(stat: "defense", stages: 2)]),
        BattleItem(name: "x-sp-atk", statBoosts: [StatBoost(stat: "special-attack", stages: 2)]),
        BattleItem(name: "x-sp-def", statBoosts: [StatBoost(stat: "special-defense", stages: 2)]),
        BattleItem(name: "x-speed", statBoosts: [StatBoost(stat: "speed", stages: 2)]),
        BattleItem(name: "max-mushrooms", statBoosts: ["attack", "defense", "special-attack", "special-defense", "speed"].map {
            StatBoost(stat: $0, stages: 1)
        }),
    ]
}
