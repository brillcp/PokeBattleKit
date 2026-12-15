import Foundation

/// One side of a fight with identity, stats, and mutable in-battle state.
///
/// Built from any ``PokemonData`` plus its ``MoveSnapshot`` loadout and the
/// ``BattleRules``. Every combatant fights at the rules' ``level`` with
/// perfect IVs, no EVs and a neutral nature, the usual baseline for even
/// competitive play, and its stats come from the main-series formulas
/// (missing base stats default to 50).
///
/// Max HP is the real HP times ``BattleRules/hpMultiplier``, which the
/// rules derive from how long a fight should last. Anything the games
/// define as a share of max HP (healing, Rest, burn and poison damage) uses
/// the real HP, ``baseMaxHP``, so it keeps its real-game size relative to
/// attacks.
///
/// `Codable`, so a host can persist a battle mid-fight and restore it later.
public struct Combatant: Sendable, Codable, Hashable {

    public let id: Int
    public let name: String
    public let frontSpriteURL: String
    public let backSpriteURL: String?
    public let typeNames: [String]
    /// The level stats and damage are computed at.
    public let level: Int
    /// Weight in hectograms, if known.
    public let weight: Int?
    /// The species' capture rate (3...255); `nil` if it can't be caught.
    public let captureRate: Int?
    /// Battle HP: the real HP times ``BattleRules/hpMultiplier`` (and any
    /// `hpBonus`).
    public let maxHP: Int
    /// The real HP at ``level``. Healing, Rest, and burn and poison damage
    /// are fractions of this rather than of ``maxHP``.
    public let baseMaxHP: Int
    /// Actual stats at ``level``, not the species' base stats.
    public let attack: Int
    public let defense: Int
    public let specialAttack: Int
    public let specialDefense: Int
    public let speed: Int
    public var currentHP: Int
    public var status: Status
    /// Turns left asleep. Each attempt to act while it's above 0 is skipped
    /// and counts it down; the attempt after it reaches 0 wakes up and acts.
    /// So a counter of N costs exactly N turns.
    public var sleepTurns: Int = 0
    /// Toxic's escalating counter. 0 for regular poison; while badly
    /// poisoned it's N on the Nth end-of-round tick, which deals N/16 of max
    /// HP (capped at 15/16).
    public var toxicCounter: Int = 0
    /// Stat stages in -6...+6, keyed by PokeAPI stat name ("attack",
    /// "special-defense", ..., "accuracy", "evasion"). Missing keys mean
    /// stage 0.
    public var statStages: [String: Int]
    public internal(set) var moves: [MoveSnapshot]
    /// PP left for each of ``moves`` that has PP, by move name. A move
    /// that isn't in here (Struggle, or one without PP) is never used up.
    /// See ``ppLeft(for:)``.
    public var ppLeft: [String: Int] = [:]
    /// Critical-hit stages added to every move's own, from Dire Hit (+2).
    public internal(set) var critStage: Int = 0
    /// Turns of Mist left from Guard Spec: while above 0 the opponent's
    /// moves can't lower this combatant's stats.
    public internal(set) var mistTurns: Int = 0
    /// Rounds this combatant has taken an action in (including ones lost to
    /// sleep, paralysis or flinching). Fake Out only works while it's 0.
    public internal(set) var turnsActive: Int = 0
    /// Set after a recharge move like Hyper Beam hits; the next action is
    /// spent recharging, so no move or item can be chosen for it.
    public internal(set) var mustRecharge: Bool = false

    /// Creates a combatant at full HP with no status or stat stages.
    ///
    /// Stats use the main-series formulas with 31 IVs, 0 EVs and a neutral
    /// nature; at level 50 these simplify to `base + 75` for HP and
    /// `base + 20` for the others.
    ///
    /// - Parameters:
    ///   - rules: Level and battle length. Pass the same rules to both
    ///     sides.
    ///   - level: This combatant's level; defaults to the rules' level. Pass
    ///     ``BattleRules/opponentLevel(for:)`` for an AI opponent. The HP
    ///     multiplier always comes from the rules' base level, so a level
    ///     gap makes the higher-level side genuinely stronger.
    ///   - hpBonus: Extra multiplier on max HP, for example to give one side
    ///     a buffer. Defaults to 1.0; leave it there for an even fight.
    public init(
        pokemon: some PokemonData,
        moves: [MoveSnapshot],
        rules: BattleRules = .standard,
        level: Int? = nil,
        hpBonus: Double = 1.0
    ) {
        let level = level ?? rules.level
        let stats = pokemon.statLookup
        self.id = pokemon.id
        self.name = pokemon.name
        self.frontSpriteURL = pokemon.frontSprite
        self.backSpriteURL = pokemon.backSprite
        self.typeNames = pokemon.typeNames
        self.level = level
        self.weight = pokemon.weightInHectograms
        self.captureRate = pokemon.captureRate.flatMap { $0 > 0 ? $0 : nil }
        self.baseMaxHP = Self.hpStat(base: stats["hp"] ?? 50, level: level)
        self.maxHP = Int(Double(baseMaxHP) * rules.hpMultiplier * hpBonus)
        self.currentHP = self.maxHP
        self.attack = Self.stat(base: stats["attack"] ?? 50, level: level)
        self.defense = Self.stat(base: stats["defense"] ?? 50, level: level)
        self.specialAttack = Self.stat(base: stats["special-attack"] ?? 50, level: level)
        self.specialDefense = Self.stat(base: stats["special-defense"] ?? 50, level: level)
        self.speed = Self.stat(base: stats["speed"] ?? 50, level: level)
        self.status = .none
        self.statStages = [:]
        self.moves = moves
        self.ppLeft = Self.fullPP(of: moves)
    }

    /// Full PP for every move in `moves` that has PP. Struggle never runs
    /// out, as in the games.
    public static func fullPP(of moves: [MoveSnapshot]) -> [String: Int] {
        var pp: [String: Int] = [:]
        for move in moves where move.name != "struggle" {
            if let max = move.pp, max > 0 { pp[move.name] = max }
        }
        return pp
    }

    /// HP: `(2 * base + IV + EV / 4) * level / 100 + level + 10`.
    public static func hpStat(base: Int, level: Int, iv: Int = 31) -> Int {
        (2 * base + iv) * level / 100 + level + 10
    }

    /// Any other stat: `(2 * base + IV + EV / 4) * level / 100 + 5`.
    public static func stat(base: Int, level: Int, iv: Int = 31) -> Int {
        (2 * base + iv) * level / 100 + 5
    }

    public var isFainted: Bool { currentHP <= 0 }
    public var isBoosted: Bool { statStages.values.contains { $0 > 0 } }
    /// Poisoned by Toxic rather than regular poison.
    public var isBadlyPoisoned: Bool { status == .poison && toxicCounter > 0 }

    /// Speed used for turn order: the speed stat scaled by its stat stage
    /// (Agility's +2 doubles it), then halved while paralyzed.
    public var effectiveSpeed: Int {
        let staged = Int(Double(speed) * statStageMultiplier(stage(for: "speed")))
        return status == .paralysis ? staged / 2 : staged
    }

    public func stage(for stat: String) -> Int { statStages[stat] ?? 0 }

    /// The stat named by its PokeAPI name ("attack", "special-defense", ...).
    public func statValue(_ stat: String) -> Int {
        switch stat {
        case "attack": attack
        case "defense": defense
        case "special-attack": specialAttack
        case "special-defense": specialDefense
        case "speed": speed
        default: 0
        }
    }

    /// A copy whose ``moves`` are only those named in `moveNames`, for AI
    /// reasoning with the information a player would have: an opponent's
    /// moves become known as they're used. With no known moves the AI's
    /// scoring assumes a generic same-type attack.
    public func knowing(onlyMoves moveNames: some Sequence<String>) -> Combatant {
        let known = Set(moveNames)
        var copy = self
        copy.moves = moves.filter { known.contains($0.name) }
        return copy
    }

    /// Adds `delta` to a stat stage, clamped to -6...+6. Returns the change
    /// that was made: less than `delta` near a limit, 0 at it.
    @discardableResult
    public mutating func applyStage(_ stat: String, delta: Int) -> Int {
        let before = stage(for: stat)
        let next = max(-6, min(6, before + delta))
        statStages[stat] = next
        return next - before
    }

    // MARK: - PP

    /// The PP `move` has left, or `nil` when it isn't used up (Struggle,
    /// a move without PP, or one this combatant doesn't carry).
    public func ppLeft(for move: some MoveData) -> Int? {
        ppLeft[move.name]
    }

    /// The most PP `move` can have, from the carried move; `nil` when it
    /// isn't used up.
    public func maxPP(for move: some MoveData) -> Int? {
        guard ppLeft[move.name] != nil else { return nil }
        return moves.first { $0.name == move.name }?.pp
    }

    /// Whether `move` can be used: it has PP left, or isn't used up.
    public func hasPP(for move: some MoveData) -> Bool {
        (ppLeft[move.name] ?? 1) > 0
    }

    /// Whether every carried move with PP has run out, so only Struggle is
    /// left, as in the games. `false` when no move is used up at all.
    public var isOutOfPP: Bool {
        let limited = moves.filter { ppLeft[$0.name] != nil }
        return !limited.isEmpty && limited.count == moves.count && limited.allSatisfy { ppLeft[$0.name] == 0 }
    }

    /// The moves that aren't at full PP.
    public var movesMissingPP: [MoveSnapshot] {
        moves.filter { move in
            guard let left = ppLeft[move.name], let max = move.pp else { return false }
            return left < max
        }
    }

    /// Restores up to `amount` PP to `moveName` (all of it with `nil`), and
    /// returns how much it restored.
    @discardableResult
    public mutating func restorePP(_ amount: Int?, to moveName: String) -> Int {
        guard let left = ppLeft[moveName], let max = moves.first(where: { $0.name == moveName })?.pp else { return 0 }
        let next = amount.map { Swift.min(max, left + $0) } ?? max
        ppLeft[moveName] = next
        return next - left
    }
}
