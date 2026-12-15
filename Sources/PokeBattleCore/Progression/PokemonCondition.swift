import Foundation

/// How a Pokémon is between battles. As in the games, it isn't healed after
/// a battle: it keeps the HP it lost and its status until it's healed or
/// given an item (``BattleItem/useOutsideBattle(on:)``).
///
/// HP is kept as lost, not as left, so a level-up's extra max HP lands on
/// top. A fainted Pokémon has no status. Asleep, it keeps the turns it has
/// left to sleep; bad poison comes back as regular poison. PP is kept as
/// used, per move, so a move learned later starts full.
public struct PokemonCondition: Codable, Hashable, Sendable {
    /// Battle HP lost; 0 at full.
    public var hpLost: Int
    public var status: Status
    /// Turns left to sleep, while ``status`` is ``Status/sleep``.
    public var sleepTurns: Int
    /// PP used, by move name; a move not in here has all of its PP.
    public var ppUsed: [String: Int]

    /// Full HP and PP, no status.
    public static let healthy = PokemonCondition()

    public init(hpLost: Int = 0, status: Status = .none, sleepTurns: Int = 0, ppUsed: [String: Int] = [:]) {
        self.hpLost = max(0, hpLost)
        self.status = status
        self.sleepTurns = status == .sleep ? max(0, sleepTurns) : 0
        self.ppUsed = ppUsed.filter { $0.value > 0 }
    }

    /// What `combatant` keeps after a battle, or after an item.
    public init(of combatant: Combatant) {
        let status = combatant.isFainted ? .none : combatant.status
        var used: [String: Int] = [:]
        for move in combatant.moves {
            guard let left = combatant.ppLeft[move.name], let max = move.pp else { continue }
            used[move.name] = max - left
        }
        self.init(hpLost: combatant.maxHP - combatant.currentHP, status: status, sleepTurns: combatant.sleepTurns, ppUsed: used)
    }

    /// Whether it has lost HP, has a status or has used PP.
    public var needsHealing: Bool {
        hpLost > 0 || status != .none || !ppUsed.isEmpty
    }

    /// `combatant`, as a battle builds it at full HP and PP, with this
    /// condition: its max HP less what was lost, its status, and each
    /// move's PP less what was used.
    public func applied(to combatant: Combatant) -> Combatant {
        var combatant = combatant
        combatant.currentHP = max(0, combatant.maxHP - hpLost)
        combatant.status = combatant.isFainted ? .none : status
        combatant.sleepTurns = combatant.status == .sleep ? sleepTurns : 0
        combatant.toxicCounter = 0
        for (name, left) in combatant.ppLeft {
            combatant.ppLeft[name] = max(0, left - (ppUsed[name] ?? 0))
        }
        return combatant
    }

    /// What `combatant` keeps, as ``init(of:)``, plus `previous`'s PP for
    /// the moves it didn't carry.
    public init(of combatant: Combatant, after previous: PokemonCondition) {
        self.init(of: combatant)
        let carried = Set(combatant.moves.map(\.name))
        for (name, used) in previous.ppUsed where !carried.contains(name) { ppUsed[name] = used }
    }
}
