import Foundation

/// An item a trainer can use from the bag during a battle, instead of a
/// move.
///
/// PokeAPI describes items only in prose (`effect_entries`), so what each
/// item does is defined here, keyed by its PokeAPI name ("hyper-potion"),
/// as a list of ``Effect``s. ``all`` is the full list the engine supports;
/// any other item has no battle effect. Using an item takes the user's turn
/// and happens before any move that round (see ``BattleEngine``).
///
/// Most items act on the user's own Pokémon; a Poké Ball acts on the
/// opponent (``target``). Whether an item can be used right now is decided
/// in one place, ``BattleState/canUse(_:by:)``.
///
/// Amounts follow the Gen VII+ games. Fixed heals are scaled up with the
/// battle's longer HP bars (see ``healAmount(for:)``), so a Potion restores
/// the same share of the bar it would in the games.
public struct BattleItem: Sendable, Hashable, Codable {

    /// One thing an item does.
    public enum Effect: Sendable, Hashable, Codable {
        /// Restores HP to the user.
        case heal(Healing)
        /// Removes any of these statuses from the user.
        case cure(Set<Status>)
        /// Raises one of the user's stats by `stages`.
        case boost(stat: String, stages: Int)
        /// Thrown at a wild opponent to catch it (see ``CatchCalculator``).
        case catchPokemon(CatchBonus)
        /// Brings a fainted Pokémon back with this much HP and no status.
        /// Only outside battle (``useOutsideBattle(on:moveName:)``): in a
        /// one-on-one battle a fainted Pokémon has already lost.
        case revive(Healing)
        /// Raises the user's critical-hit stage by this much (Dire Hit).
        /// Fails once it's raised.
        case critBoost(stages: Int)
        /// Shrouds the user in Mist for this many turns, so the opponent's
        /// moves can't lower its stats (Guard Spec). Fails while it lasts.
        case mist(turns: Int)
        /// Restores PP (Ether, Elixir).
        case restorePP(PPRestore)
    }

    /// How much PP an item restores, and to which moves.
    public struct PPRestore: Sendable, Hashable, Codable {
        /// PP restored to each move; `nil` for all of it.
        public let amount: Int?
        /// Every move (Elixir), or the one the player picks (Ether).
        public let allMoves: Bool

        public init(amount: Int?, allMoves: Bool) {
            self.amount = amount
            self.allMoves = allMoves
        }
    }

    /// Critical-hit stages Dire Hit adds, as in Gen VII+.
    public static let direHitStages = 2
    /// Turns Guard Spec's Mist lasts, counting the turn it's used.
    public static let mistTurns = 5

    /// Who an item acts on.
    public enum Target: Sendable, Hashable {
        /// The user's own Pokémon.
        case user
        /// The opposing Pokémon.
        case opponent
    }

    /// How much HP an item restores.
    public enum Healing: Sendable, Hashable, Codable {
        /// A fixed amount of real-game HP, scaled to the battle's HP bar.
        case hp(Int)
        /// Half the max HP (Revive).
        case half
        /// A quarter of the max HP (Sitrus Berry).
        case quarter
        /// All the way to full.
        case full
    }

    /// How a Poké Ball changes the odds of a catch. See
    /// ``CatchCalculator``.
    public enum CatchBonus: Sendable, Hashable, Codable {
        /// A fixed multiplier: 1 for a Poké Ball, 1.5 Great, 2 Ultra.
        case multiplier(Double)
        /// Always catches (Master Ball).
        case always
        /// 5× on the thrower's first turn, otherwise 1× (Quick Ball).
        case quick
        /// 1× growing by about 0.3× each turn, up to 4× (Timer Ball).
        case timer
        /// 3.5× against Water and Bug types (Net Ball).
        case net
        /// Better the lower the target's level, below level 30 (Nest Ball).
        case nest
        /// 3× at night (Dusk Ball).
        case dusk
        /// 3.5× when the species has been caught before (Repeat Ball).
        case repeatCatch
    }

    /// PokeAPI name, also the item's identity.
    public let name: String
    /// What the item does, applied in order (Full Restore heals, then
    /// cures).
    public let effects: [Effect]

    public init(name: String, effects: [Effect]) {
        self.name = name
        self.effects = effects
    }

    /// Who the item acts on: the opponent for a Poké Ball, otherwise the
    /// user's own Pokémon.
    public var target: Target {
        isPokeBall ? .opponent : .user
    }

    /// The side the item acts on when `side` uses it: its own Pokémon, or
    /// the opponent's for a Poké Ball.
    public func targetSide(whenUsedBy side: Side) -> Side {
        target == .user ? side : side.opposite
    }

    /// Whether it's a Poké Ball: it catches the opponent rather than
    /// helping the user.
    public var isPokeBall: Bool { catchBonus != nil }

    /// Whether using it counts toward ``BattleState/itemUseLimit``. Items
    /// for the user's own Pokémon do; Poké Balls don't.
    public var countsTowardLimit: Bool { target == .user }

    /// The ball's bonus, for an item that catches.
    public var catchBonus: CatchBonus? {
        for case .catchPokemon(let bonus) in effects { return bonus }
        return nil
    }

    /// Statuses the item cures.
    public var cures: Set<Status> {
        effects.reduce(into: []) { result, effect in
            if case .cure(let statuses) = effect { result.formUnion(statuses) }
        }
    }

    /// Whether the item heals.
    public var heals: Bool {
        effects.contains { if case .heal = $0 { true } else { false } }
    }

    /// The stats the item raises.
    public var boostedStats: [String] {
        effects.compactMap { if case .boost(let stat, _) = $0 { stat } else { nil } }
    }

    /// The PP the item restores, for an Ether or Elixir.
    public var ppRestore: PPRestore? {
        for case .restorePP(let restore) in effects { return restore }
        return nil
    }

    /// Whether the item is used on one of the Pokémon's moves, which the
    /// player picks (Ether, Max Ether, Leppa Berry).
    public var targetsMove: Bool {
        ppRestore.map { !$0.allMoves } ?? false
    }

    /// HP this item would restore to `combatant` right now: the item's
    /// real-game amount scaled by how much bigger the battle HP bar is
    /// (``Combatant/maxHP`` over ``Combatant/baseMaxHP``), capped at the
    /// missing HP. 0 for items that don't heal.
    public func healAmount(for combatant: Combatant) -> Int {
        let missing = max(0, combatant.maxHP - combatant.currentHP)
        var total = 0
        for case .heal(let healing) in effects {
            total += healing.amount(for: combatant)
        }
        return min(missing, total)
    }

    /// Whether this item would do anything for `combatant` as the user:
    /// restore HP, cure its status, raise a stat that isn't at +6 yet, or
    /// restore PP (to `moveName`, for an item used on one move; to any
    /// move without it). Always `false` for a Poké Ball, which acts on the
    /// opponent; use ``BattleState/canUse(_:by:moveName:)`` for the full
    /// rule.
    public func hasEffect(on combatant: Combatant, moveName: String? = nil) -> Bool {
        effects.contains { hasEffect($0, on: combatant, moveName: moveName) }
    }

    /// Whether `effect` would do anything for `combatant`. Healing, cures
    /// and PP need it standing; a revive needs it fainted.
    func hasEffect(_ effect: Effect, on combatant: Combatant, moveName: String? = nil) -> Bool {
        switch effect {
        case .heal: !combatant.isFainted && healAmount(for: combatant) > 0
        case .cure(let statuses): !combatant.isFainted && statuses.contains(combatant.status)
        case .boost(let stat, _): combatant.stage(for: stat) < 6
        case .catchPokemon: false
        case .revive: combatant.isFainted
        case .critBoost: combatant.critStage == 0
        case .mist: combatant.mistTurns == 0
        case .restorePP(let restore):
            !combatant.isFainted && Self.movesToRestore(restore, on: combatant, moveName: moveName).isEmpty == false
        }
    }

    /// The moves `restore` would give PP to: every move missing some for
    /// an Elixir; for an Ether, `moveName` if it's missing some, or any
    /// move missing some when no move is named yet.
    static func movesToRestore(_ restore: PPRestore, on combatant: Combatant, moveName: String?) -> [String] {
        let missing = combatant.movesMissingPP.map(\.name)
        if restore.allMoves || moveName == nil { return missing }
        return missing.filter { $0 == moveName }
    }
}

extension BattleItem.Healing {
    /// The HP this restores to `combatant`, before capping at its max: a
    /// fixed amount scaled by how much bigger the battle HP bar is
    /// (``Combatant/maxHP`` over ``Combatant/baseMaxHP``), a quarter,
    /// half, or all of its max HP.
    func amount(for combatant: Combatant) -> Int {
        switch self {
        case .full:
            return combatant.maxHP
        case .half:
            return max(1, combatant.maxHP / 2)
        case .quarter:
            return max(1, combatant.maxHP / 4)
        case .hp(let amount):
            let scale = Double(combatant.maxHP) / Double(max(1, combatant.baseMaxHP))
            return Int((Double(amount) * scale).rounded())
        }
    }
}

// MARK: - Catalogue

public extension BattleItem {
    /// Every item the engine supports.
    static let all: [BattleItem] = healingItems + statusCures + revivalItems + statBoostItems + battleBoosters + ppItems + balls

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
        BattleItem(name: "potion", effects: [.heal(.hp(20))]),
        BattleItem(name: "oran-berry", effects: [.heal(.hp(10))]),
        BattleItem(name: "sitrus-berry", effects: [.heal(.quarter)]),
        BattleItem(name: "berry-juice", effects: [.heal(.hp(20))]),
        BattleItem(name: "sweet-heart", effects: [.heal(.hp(20))]),
        BattleItem(name: "fresh-water", effects: [.heal(.hp(30))]),
        BattleItem(name: "soda-pop", effects: [.heal(.hp(50))]),
        BattleItem(name: "super-potion", effects: [.heal(.hp(60))]),
        BattleItem(name: "energy-powder", effects: [.heal(.hp(60))]),
        BattleItem(name: "lemonade", effects: [.heal(.hp(70))]),
        BattleItem(name: "moomoo-milk", effects: [.heal(.hp(100))]),
        BattleItem(name: "hyper-potion", effects: [.heal(.hp(120))]),
        BattleItem(name: "energy-root", effects: [.heal(.hp(120))]),
        BattleItem(name: "max-potion", effects: [.heal(.full)]),
        BattleItem(name: "full-restore", effects: [.heal(.full), .cure(anyStatus)]),
    ]

    /// Usable only outside battle (``useOutsideBattle(on:)``).
    static let revivalItems: [BattleItem] = [
        BattleItem(name: "revive", effects: [.revive(.half)]),
        BattleItem(name: "max-revive", effects: [.revive(.full)]),
        BattleItem(name: "revival-herb", effects: [.revive(.full)]),
        BattleItem(name: "max-honey", effects: [.revive(.full)]),
    ]

    static let statusCures: [BattleItem] = [
        BattleItem(name: "antidote", effects: [.cure([.poison])]),
        BattleItem(name: "pecha-berry", effects: [.cure([.poison])]),
        BattleItem(name: "burn-heal", effects: [.cure([.burn])]),
        BattleItem(name: "rawst-berry", effects: [.cure([.burn])]),
        BattleItem(name: "ice-heal", effects: [.cure([.freeze])]),
        BattleItem(name: "aspear-berry", effects: [.cure([.freeze])]),
        BattleItem(name: "awakening", effects: [.cure([.sleep])]),
        BattleItem(name: "chesto-berry", effects: [.cure([.sleep])]),
        BattleItem(name: "paralyze-heal", effects: [.cure([.paralysis])]),
        BattleItem(name: "cheri-berry", effects: [.cure([.paralysis])]),
        BattleItem(name: "full-heal", effects: [.cure(anyStatus)]),
        BattleItem(name: "heal-powder", effects: [.cure(anyStatus)]),
        BattleItem(name: "lum-berry", effects: [.cure(anyStatus)]),
        BattleItem(name: "lava-cookie", effects: [.cure(anyStatus)]),
        BattleItem(name: "old-gateau", effects: [.cure(anyStatus)]),
        BattleItem(name: "casteliacone", effects: [.cure(anyStatus)]),
        BattleItem(name: "lumiose-galette", effects: [.cure(anyStatus)]),
        BattleItem(name: "shalour-sable", effects: [.cure(anyStatus)]),
        BattleItem(name: "big-malasada", effects: [.cure(anyStatus)]),
        BattleItem(name: "pewter-crunchies", effects: [.cure(anyStatus)]),
        BattleItem(name: "rage-candy-bar", effects: [.cure(anyStatus)]),
    ]

    static let balls: [BattleItem] = [
        BattleItem(name: "poke-ball", effects: [.catchPokemon(.multiplier(1))]),
        BattleItem(name: "premier-ball", effects: [.catchPokemon(.multiplier(1))]),
        BattleItem(name: "luxury-ball", effects: [.catchPokemon(.multiplier(1))]),
        BattleItem(name: "cherish-ball", effects: [.catchPokemon(.multiplier(1))]),
        BattleItem(name: "heal-ball", effects: [.catchPokemon(.multiplier(1))]),
        BattleItem(name: "great-ball", effects: [.catchPokemon(.multiplier(1.5))]),
        BattleItem(name: "ultra-ball", effects: [.catchPokemon(.multiplier(2))]),
        BattleItem(name: "master-ball", effects: [.catchPokemon(.always)]),
        BattleItem(name: "quick-ball", effects: [.catchPokemon(.quick)]),
        BattleItem(name: "timer-ball", effects: [.catchPokemon(.timer)]),
        BattleItem(name: "net-ball", effects: [.catchPokemon(.net)]),
        BattleItem(name: "nest-ball", effects: [.catchPokemon(.nest)]),
        BattleItem(name: "dusk-ball", effects: [.catchPokemon(.dusk)]),
        BattleItem(name: "repeat-ball", effects: [.catchPokemon(.repeatCatch)]),
        BattleItem(name: "sport-ball", effects: [.catchPokemon(.multiplier(1.5))]),
        BattleItem(name: "friend-ball", effects: [.catchPokemon(.multiplier(1))]),
    ]

    static let statBoostItems: [BattleItem] = [
        BattleItem(name: "x-attack", effects: [.boost(stat: "attack", stages: 2)]),
        BattleItem(name: "x-defense", effects: [.boost(stat: "defense", stages: 2)]),
        BattleItem(name: "x-sp-atk", effects: [.boost(stat: "special-attack", stages: 2)]),
        BattleItem(name: "x-sp-def", effects: [.boost(stat: "special-defense", stages: 2)]),
        BattleItem(name: "x-speed", effects: [.boost(stat: "speed", stages: 2)]),
        BattleItem(name: "max-mushrooms", effects: ["attack", "defense", "special-attack", "special-defense", "speed"].map {
            .boost(stat: $0, stages: 1)
        }),
        BattleItem(name: "x-accuracy", effects: [.boost(stat: "accuracy", stages: 2)]),
    ]

    static let battleBoosters: [BattleItem] = [
        BattleItem(name: "dire-hit", effects: [.critBoost(stages: direHitStages)]),
        BattleItem(name: "guard-spec", effects: [.mist(turns: mistTurns)]),
    ]

    static let ppItems: [BattleItem] = [
        BattleItem(name: "ether", effects: [.restorePP(PPRestore(amount: 10, allMoves: false))]),
        BattleItem(name: "max-ether", effects: [.restorePP(PPRestore(amount: nil, allMoves: false))]),
        BattleItem(name: "elixir", effects: [.restorePP(PPRestore(amount: 10, allMoves: true))]),
        BattleItem(name: "max-elixir", effects: [.restorePP(PPRestore(amount: nil, allMoves: true))]),
        BattleItem(name: "leppa-berry", effects: [.restorePP(PPRestore(amount: 10, allMoves: false))]),
    ]
}
