import Foundation

/// How a Pokémon is between battles. As in the games, it isn't healed after
/// a battle: it keeps the HP it lost and its status until it's healed or
/// given an item (``BattleItem/useOutsideBattle(on:)``).
///
/// HP is kept as lost, not as left, so a level-up's extra max HP lands on
/// top. A fainted Pokémon has no status. Asleep, it keeps the turns it has
/// left to sleep; bad poison comes back as regular poison.
public struct PokemonCondition: Codable, Hashable, Sendable {
    /// Battle HP lost; 0 at full.
    public var hpLost: Int
    public var status: Status
    /// Turns left to sleep, while ``status`` is ``Status/sleep``.
    public var sleepTurns: Int

    /// Full HP, no status.
    public static let healthy = PokemonCondition()

    public init(hpLost: Int = 0, status: Status = .none, sleepTurns: Int = 0) {
        self.hpLost = max(0, hpLost)
        self.status = status
        self.sleepTurns = status == .sleep ? max(0, sleepTurns) : 0
    }

    /// What `combatant` keeps after a battle, or after an item.
    public init(of combatant: Combatant) {
        let status = combatant.isFainted ? .none : combatant.status
        self.init(hpLost: combatant.maxHP - combatant.currentHP, status: status, sleepTurns: combatant.sleepTurns)
    }

    /// Whether it has lost HP or has a status.
    public var needsHealing: Bool {
        hpLost > 0 || status != .none
    }

    /// `combatant`, as a battle builds it at full HP, with this condition:
    /// its max HP less what was lost, and its status.
    public func applied(to combatant: Combatant) -> Combatant {
        var combatant = combatant
        combatant.currentHP = max(0, combatant.maxHP - hpLost)
        combatant.status = combatant.isFainted ? .none : status
        combatant.sleepTurns = combatant.status == .sleep ? sleepTurns : 0
        combatant.toxicCounter = 0
        return combatant
    }
}
