import Foundation
import PokeBattleCore

/// Move-evaluation primitive used by both move-pick and loadout-pick
/// strategies. Higher score = better for the fighter.
///
/// Everything is scored in one unit, *HP of damage*, so attacks and
/// support moves compete on the same scale:
/// - An attack is worth the damage it's expected to deal (capped at the
///   target's remaining HP), plus a bonus for a likely KO.
/// - A support move is worth the damage it gains or prevents over the next
///   few actions. A Swords Dance is worth the extra damage of the attacks
///   after it, a burn the damage the opponent won't deal, a heal the extra
///   actions it buys. To work that out the scorer builds a short
///   ``Outlook`` of the fight: each side's best expected damage per action,
///   who moves first, and how many actions each side gets before fainting.
///
/// The fighter's and opponent's ``Combatant/moves`` are used for those
/// damage figures. A combatant without moves (for example while choosing a
/// loadout) is assumed to have an 80-power same-type attack in its better
/// attacking stat.
///
/// Scores are deterministic: damage comes from
/// ``DamageCalculator/estimateDamage(move:attacker:defender:typeChart:)``.
/// The randomness in move choice lives in
/// ``MoveStrategy/heuristicPick(attacker:defender:moves:typeChart:recentMoves:difficulty:)``.
public enum MoveScoring {

    /// Score of `move` for `fighter` against `opponent` in the current
    /// state, without in-battle history. Used for ranking loadout
    /// candidates and as the base of
    /// ``inBattleScore(move:attacker:defender:typeChart:recentMoves:)``.
    ///
    /// Damaging moves:
    /// - expected damage (top roll x 0.925 average roll x accuracy), capped
    ///   at the target's remaining HP so overkill counts for nothing,
    /// - +``Weights/koBonus`` x the chance it KOs (accounting for accuracy
    ///   and the damage roll), or +``Weights/twoHitKOBonus`` when two hits
    ///   would KO,
    /// - the value of its secondary effects (ailment, stat changes, flinch,
    ///   drain, recoil) weighted by their chance, which is how Close
    ///   Combat's Defense drops or Flame Charge's Speed boost are priced,
    /// - minus the action lost to a recharge (Hyper Beam) when it doesn't KO.
    ///
    /// Support moves are worth the HP-of-damage they gain or prevent (see
    /// the type docs), times their accuracy. One that would do nothing (a
    /// heal at full HP, a status on an already-statused target, a boost at
    /// +6) scores 0.
    ///
    /// Moves that can't work at all score ``Weights/disallowed``: a move
    /// the target's type is immune to, Thunder Wave into a Ground type,
    /// Venom Drench or Dream Eater without the right target status, or Fake
    /// Out after the first turn.
    public static func score(
        move: some MoveData,
        fighter: Combatant,
        opponent: Combatant,
        typeChart: some TypeEffectivenessProviding
    ) -> Double {
        let move = move.resolved(for: fighter)
        guard isUsable(move, attacker: fighter, defender: opponent, typeChart: typeChart) else {
            return Weights.disallowed
        }
        let outlook = Outlook(fighter: fighter, opponent: opponent, typeChart: typeChart)
        if move.isDamage, move.damageClassKind != .status {
            return damageScore(move: move, fighter: fighter, opponent: opponent, outlook: outlook, typeChart: typeChart)
        }
        let accuracy = Double(move.accuracy ?? 100) / 100
        return effectValue(of: move, chance: 1, fighter: fighter, opponent: opponent, outlook: outlook, typeChart: typeChart) * accuracy
    }

    /// In-battle score: ``score(move:fighter:opponent:typeChart:)`` adjusted
    /// for the turn order threat and recent history. `recentMoves` is the
    /// rolling window of move names the AI has picked on prior turns
    /// (newest last).
    ///
    /// Adjustments:
    /// - **Speed threat.** If the defender moves first and can KO the
    ///   attacker this turn, any move without priority is only worth what
    ///   it's worth if the defender misses, so its score is scaled by the
    ///   chance of surviving. Priority moves aren't, so a nearly-fainted AI
    ///   gets its last hit in with Quick Attack or Bullet Punch.
    /// - **Variety.** Repeating the same move costs a mild
    ///   ``Weights/repeatPenalty`` per turn of the current streak, which
    ///   only changes the pick between near-equal moves; a clearly best
    ///   move still gets used every turn.
    /// - **Back-to-back recharge.** A recharge move scores only 20% when any
    ///   recharge move is in the window, to avoid chaining lost turns.
    /// - **Redundant status.** Pure status moves lose
    ///   ``Weights/redundantStatusPenalty`` when the defender already has a
    ///   status, so they sort below any useful move. Damaging moves with a
    ///   secondary ailment aren't penalized.
    public static func inBattleScore(
        move: some MoveData,
        attacker: Combatant,
        defender: Combatant,
        typeChart: some TypeEffectivenessProviding,
        recentMoves: [String]
    ) -> Double {
        var score = Self.score(move: move, fighter: attacker, opponent: defender, typeChart: typeChart)
        guard score > Weights.disallowed else { return score }

        let outlook = Outlook(fighter: attacker, opponent: defender, typeChart: typeChart)
        if outlook.isThreatened, !outlook.weMoveFirst, move.priority <= 0, score > 0 {
            score *= 1 - outlook.theirKOChance * (outlook.speedTie ? 0.5 : 1)
        }

        // Tempo: each non-attacking move in a row is worth half the last.
        // A support move's value assumes its effect sticks, but the
        // opponent can undo it (Swords Dance against Charm), and two
        // support-minded AIs would otherwise trade effects forever. Setting
        // up stays worthwhile; looping can't.
        if !move.isDamage, score > 0 {
            let supportStreak = recentMoves.reversed().prefix { name in
                attacker.moves.first { $0.name == name }.map { !$0.isDamage } ?? false
            }.count
            score *= pow(Weights.supportStreakDecay, Double(supportStreak))
        }

        let streak = recentMoves.suffix(4).reversed().prefix(while: { $0 == move.name }).count
        score -= Double(streak) * Weights.repeatPenalty

        if move.isRechargeMove,
           recentMoves.contains(where: { MoveClassification.rechargeMoves.contains($0) }) {
            score *= Weights.rechargeRecentMult
        }

        if !move.isDamage, defender.status != .none, Status(ailment: move.ailment) != .none {
            score -= Weights.redundantStatusPenalty
        }
        return score
    }

    /// Whether `move` can have any effect: false for a move out of PP,
    /// moves the defender's type is immune to, Thunder Wave into a Ground
    /// type, Venom Drench and Dream Eater without a poisoned or sleeping
    /// target, and Fake Out after the attacker's first turn.
    public static func isUsable(
        _ move: some MoveData,
        attacker: Combatant,
        defender: Combatant,
        typeChart: some TypeEffectivenessProviding
    ) -> Bool {
        guard attacker.hasPP(for: move) else { return false }
        let move = move.resolved(for: attacker)
        if MoveClassification.requiresPoisonedTarget.contains(move.name), defender.status != .poison { return false }
        if MoveClassification.requiresSleepingTarget.contains(move.name), defender.status != .sleep { return false }
        if MoveClassification.firstTurnOnlyMoves.contains(move.name), attacker.turnsActive > 0 { return false }
        let checksType = (move.isDamage && move.damageClassKind != .status)
            || MoveClassification.respectsTypeImmunity.contains(move.name)
        if checksType, typeChart.multiplier(attacking: move.typeName, defenders: defender.typeNames) == 0 {
            return false
        }
        return true
    }

    /// Expected damage of one use of `move`: the top roll times the
    /// average roll (0.925) times accuracy. 0 if it can't deal damage.
    public static func expectedDamage(
        _ move: some MoveData,
        attacker: Combatant,
        defender: Combatant,
        typeChart: some TypeEffectivenessProviding
    ) -> Double {
        guard isUsable(move, attacker: attacker, defender: defender, typeChart: typeChart) else { return 0 }
        let estimate = DamageCalculator.estimateDamage(move: move, attacker: attacker, defender: defender, typeChart: typeChart)
        return Double(estimate) * Weights.averageRoll * BattleEngine.hitChance(of: move, attacker: attacker, defender: defender)
    }
}
