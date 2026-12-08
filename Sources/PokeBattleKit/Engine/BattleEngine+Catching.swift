import Foundation

// MARK: - Catching

extension BattleEngine {
    /// Rolls a catch of `side`'s opponent with a ball of `bonus` (see
    /// ``CatchCalculator``): ``Event/ballShook(_:count:)``, then
    /// ``Event/caught(_:)``, which ends the battle in ``resolveRound(player:opponent:using:)``,
    /// or ``Event/brokeFree(_:)``. `thrower` is the thrower as it was before
    /// this turn. Only reached once ``BattleState/canUse(_:by:)`` allowed
    /// the throw, so the battle is wild and the target has a capture rate.
    mutating func rollCatch(
        _ bonus: BattleItem.CatchBonus,
        thrower: Combatant,
        side: Side,
        events: inout [Event],
        round: inout Round,
        using generator: inout some RandomNumberGenerator
    ) {
        let target = side.opposite
        guard let encounter = state.wild, let rate = combatant(target).captureRate else { return }
        let x = CatchCalculator.catchValue(
            rate: rate,
            maxHP: combatant(target).maxHP,
            currentHP: combatant(target).currentHP,
            ball: CatchCalculator.multiplier(bonus, thrower: thrower, target: combatant(target), encounter: encounter),
            status: combatant(target).status
        )
        let passed = CatchCalculator.rollChecks(catchValue: x, using: &generator)
        events.append(.ballShook(target, count: min(3, passed)))
        if passed == 4 {
            events.append(.caught(target))
            round.caught = target
        } else {
            events.append(.brokeFree(target))
        }
    }
}
