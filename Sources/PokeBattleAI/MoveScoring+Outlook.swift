import Foundation
import PokeBattleCore

// MARK: - Outlook

extension MoveScoring {
    /// A rough forecast of the fight from the fighter's point of view, used
    /// to price moves whose value plays out over several turns.
    struct Outlook {
        /// Best expected damage per action, each way.
        let ourDamage: Double
        let theirDamage: Double
        /// The opponent's best top-roll damage and the chance (its
        /// accuracy) that it lands, for the speed-threat check.
        let theirMaxDamage: Int
        let theirKOChance: Double
        /// Strictly faster; a tie is a coin flip, flagged by ``speedTie``.
        let weMoveFirst: Bool
        let speedTie: Bool
        /// Actions each side gets before fainting (including this turn's),
        /// capped at ``cap``. On a speed tie each side is half a turn
        /// ahead on average, hence the fractions.
        let ourActions: Double
        let theirActions: Double
        let fighterHP: Int

        static let cap = 6.0

        /// Whether the opponent's best move can KO the fighter this turn.
        var isThreatened: Bool { theirMaxDamage >= fighterHP }

        init(fighter: Combatant, opponent: Combatant, typeChart: some TypeEffectivenessProviding) {
            let ours = MoveScoring.best(attacker: fighter, defender: opponent, typeChart: typeChart)
            let theirs = MoveScoring.best(attacker: opponent, defender: fighter, typeChart: typeChart)
            ourDamage = ours.expected
            theirDamage = theirs.expected
            theirMaxDamage = theirs.maxDamage
            theirKOChance = theirs.maxDamage >= fighter.currentHP ? theirs.accuracy : 0
            weMoveFirst = fighter.effectiveSpeed > opponent.effectiveSpeed
            speedTie = fighter.effectiveSpeed == opponent.effectiveSpeed
            fighterHP = fighter.currentHP
            let hitsWeTake = Self.hits(toKO: fighter.currentHP, at: theirs.expected)
            let hitsTheyTake = Self.hits(toKO: opponent.currentHP, at: ours.expected)
            // Moving first means getting an action in before each hit taken.
            let ourHeadStart = speedTie ? 0.5 : (weMoveFirst ? 1 : 0)
            ourActions = max(0, min(Self.cap, hitsWeTake - 1 + ourHeadStart))
            theirActions = max(0, min(Self.cap, hitsTheyTake - ourHeadStart))
        }

        static func hits(toKO hp: Int, at damage: Double) -> Double {
            guard damage > 0 else { return cap + 1 }
            return (Double(hp) / damage).rounded(.up)
        }
    }

    /// The attacker's best usable move by expected damage. A combatant
    /// without moves is assumed to have an 80-power same-type attack.
    static func best(
        attacker: Combatant,
        defender: Combatant,
        typeChart: some TypeEffectivenessProviding
    ) -> (expected: Double, maxDamage: Int, accuracy: Double) {
        let moves = attacker.moves.isEmpty ? [probeMove(for: attacker, against: defender, typeChart: typeChart)] : attacker.moves
        var result: (expected: Double, maxDamage: Int, accuracy: Double) = (0, 0, 0)
        for move in moves where move.isDamage {
            let expected = expectedDamage(move, attacker: attacker, defender: defender, typeChart: typeChart)
            if expected > result.expected {
                let maxDamage = DamageCalculator.estimateDamage(move: move, attacker: attacker, defender: defender, typeChart: typeChart)
                result = (expected, maxDamage, BattleEngine.hitChance(of: move, attacker: attacker, defender: defender))
            }
        }
        return result
    }

    /// Stand-in attack for a combatant whose moves aren't known: 80 power,
    /// its best same-type matchup, in its better attacking stat.
    static func probeMove(
        for attacker: Combatant,
        against defender: Combatant,
        typeChart: some TypeEffectivenessProviding
    ) -> MoveSnapshot {
        let type = attacker.typeNames.max {
            typeChart.multiplier(attacking: $0, defenders: defender.typeNames)
                < typeChart.multiplier(attacking: $1, defenders: defender.typeNames)
        } ?? "normal"
        let damageClass: DamageClass = attacker.attack >= attacker.specialAttack ? .physical : .special
        return MoveSnapshot(
            name: "probe", displayName: "Probe", power: 80, accuracy: 100, priority: 0,
            damageClass: damageClass.rawValue, typeName: type, ailment: "none", ailmentChance: 0,
            drain: 0, healing: 0, effectChance: nil, statChangeNames: [], statChangeDeltas: [],
            isRechargeMove: false, hasSelfDebuff: false
        )
    }
}
