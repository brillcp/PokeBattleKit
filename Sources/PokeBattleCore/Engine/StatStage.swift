import Foundation

private let maxStage = 6
private let base = 2.0

/// Stat stage multiplier per the standard Pokemon formula.
///
/// Positive stages add to the numerator, negative stages to the
/// denominator: `(2 + s) / 2` for boosts and `2 / (2 - s)` for drops. So each
/// +1 adds half the base stat (+1 = 1.5x, +2 = 2x, ... +6 = 4x), while drops
/// mirror that (-1 = 0.67x, -2 = 0.5x, ... -6 = 0.25x) and can never reach
/// zero. Stage 0 = 1.0x. Inputs outside -6...+6 are clamped.
///
/// Used for attack, defense, special attack and special defense in
/// ``DamageCalculator``, and for speed in ``Combatant/effectiveSpeed`` (turn
/// order). Accuracy and evasion use ``accuracyStageMultiplier(_:)``.
func statStageMultiplier(_ stage: Int) -> Double {
    let s = max(-maxStage, min(maxStage, stage))
    return s >= 0 ? (base + Double(s)) / base : base / (base - Double(s))
}

/// Hit-chance multiplier for a combined accuracy stage (the attacker's
/// accuracy minus the defender's evasion, clamped to -6...+6), as in the
/// games: `(3 + s) / 3` up, `3 / (3 - s)` down. +1 is 4/3, -1 is 3/4, -6 is
/// 1/3.
func accuracyStageMultiplier(_ stage: Int) -> Double {
    let s = max(-maxStage, min(maxStage, stage))
    return s >= 0 ? (3 + Double(s)) / 3 : 3 / (3 - Double(s))
}

public extension BattleEngine {
    /// The chance `move` hits `defender` when `attacker` uses it: the
    /// move's accuracy times the accuracy and evasion stages, at most 1. A
    /// move without accuracy never misses, whatever the stages.
    static func hitChance(of move: some MoveData, attacker: Combatant, defender: Combatant) -> Double {
        guard let accuracy = move.accuracy else { return 1 }
        let stage = attacker.stage(for: "accuracy") - defender.stage(for: "evasion")
        return min(1, Double(accuracy) / 100 * accuracyStageMultiplier(stage))
    }
}
