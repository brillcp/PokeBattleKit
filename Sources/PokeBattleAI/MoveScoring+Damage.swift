import Foundation
import PokeBattleCore

// MARK: - Damaging moves

extension MoveScoring {
    /// See ``score(move:fighter:opponent:typeChart:)`` for the breakdown.
    static func damageScore(
        move: some MoveData,
        fighter: Combatant,
        opponent: Combatant,
        outlook: Outlook,
        typeChart: some TypeEffectivenessProviding
    ) -> Double {
        let accuracy = BattleEngine.hitChance(of: move, attacker: fighter, defender: opponent)
        let estimate = Double(DamageCalculator.estimateDamage(move: move, attacker: fighter, defender: opponent, typeChart: typeChart))
        let hp = Double(opponent.currentHP)
        let dealt = min(estimate * Weights.averageRoll, hp)

        // The roll is uniform in 85-100% of the top damage, so the chance it
        // covers the remaining HP is linear across that range.
        let rollKOChance: Double = {
            if estimate * 0.85 >= hp { return 1 }
            if estimate < hp { return 0 }
            return (estimate - hp) / (estimate * 0.15)
        }()
        // Focus Punch fails if its user is hit first, and with -3
        // priority it always goes last: against an opponent that can
        // attack, it's only worth what it does if the opponent doesn't.
        let landChance = move.name == "focus-punch" && outlook.theirDamage > 0 ? 0.1 : 1.0
        let koChance = rollKOChance * accuracy * landChance

        var score = dealt * accuracy * landChance + Weights.koBonus * koChance
        if rollKOChance == 0, estimate * 2 >= hp { score += Weights.twoHitKOBonus * accuracy }

        // Secondary effects only matter if the fight goes on.
        let goesOn = 1 - koChance
        let effectChance = move.effectChance.map { Double($0) / 100 } ?? 1
        score += effectValue(of: move, chance: effectChance, fighter: fighter, opponent: opponent, outlook: outlook, typeChart: typeChart)
            * accuracy * goesOn

        if move.flinchChance > 0, outlook.weMoveFirst || move.priority > 0 {
            score += Double(move.flinchChance) / 100 * outlook.theirDamage * accuracy * goesOn
        }
        if move.drain > 0 {
            let missing = Double(fighter.maxHP - fighter.currentHP)
            score += min(dealt * Double(move.drain) / 100, missing) * 0.5 * accuracy
        } else if move.drain < 0 {
            score -= dealt * Double(-move.drain) / 100 * 0.6 * accuracy
        }
        if move.healing < 0 {
            score -= Double(fighter.baseMaxHP * -move.healing / 100) * 0.6 * accuracy
        }
        if move.isRechargeMove { score -= outlook.ourDamage * goesOn }
        return score
    }
}
