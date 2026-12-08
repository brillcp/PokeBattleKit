import Foundation
import PokeBattleCore

// MARK: - Effects

extension MoveScoring {
    /// What the move's non-damage effects are worth: stat changes, the
    /// ailment, and healing. `chance` is the probability the stat changes
    /// apply (a damaging move's `effectChance`; 1 for status moves).
    /// Damaging moves' ailments use their own `ailmentChance`.
    static func effectValue(
        of move: some MoveData,
        chance: Double,
        fighter: Combatant,
        opponent: Combatant,
        outlook: Outlook,
        typeChart: some TypeEffectivenessProviding
    ) -> Double {
        var value = 0.0
        let changes = move.statChanges
        if !changes.isEmpty {
            var f = fighter
            var o = opponent
            for change in changes {
                if change.target == .user { f.applyStage(change.stat, delta: change.delta) }
                else { o.applyStage(change.stat, delta: change.delta) }
            }
            value += stateChangeValue(fighter: f, opponent: o, before: outlook, typeChart: typeChart) * chance
        }

        let ailment = Status(ailment: move.ailment)
        if ailment != .none {
            let ailmentChance = move.ailmentChance > 0 ? Double(move.ailmentChance) / 100 : (move.isDamage ? 0 : 1)
            value += statusValue(ailment, isToxic: move.inflictsBadPoison, fighter: fighter, opponent: opponent, outlook: outlook, typeChart: typeChart)
                * ailmentChance
        }

        if !move.isDamage {
            if move.name == "rest" {
                value += restValue(fighter: fighter, opponent: opponent, outlook: outlook, typeChart: typeChart)
            } else if move.healing > 0 {
                var f = fighter
                f.currentHP = min(f.maxHP, f.currentHP + f.baseMaxHP * move.healing / 100)
                value += (Outlook(fighter: f, opponent: opponent, typeChart: typeChart).ourActions - outlook.ourActions)
                    * outlook.ourDamage * Weights.futureDiscount
            }
        }
        return value
    }

    /// Damage gained or prevented over the next few actions by moving from
    /// the current state (`before`) to `fighter` and `opponent`. Offensive
    /// gains count for the fighter's next ``Weights/horizon`` actions after
    /// this one, defensive gains for the opponent's next actions, and
    /// flipping the turn order is worth half a hit.
    static func stateChangeValue(
        fighter: Combatant,
        opponent: Combatant,
        before: Outlook,
        typeChart: some TypeEffectivenessProviding
    ) -> Double {
        let after = Outlook(fighter: fighter, opponent: opponent, typeChart: typeChart)
        let ourFuture = max(0, min(before.ourActions - 1, Double(Weights.horizon)))
        let theirFuture = min(before.theirActions, Double(Weights.horizon + 1))
        var value = (after.ourDamage - before.ourDamage) * ourFuture
            + (before.theirDamage - after.theirDamage) * theirFuture
        if after.weMoveFirst, !before.weMoveFirst { value += before.ourDamage * 0.5 * min(1, ourFuture) }
        if !after.weMoveFirst, before.weMoveFirst { value -= before.theirDamage * 0.5 }
        // A boost can't be worth more than finishing the opponent.
        return min(value, Double(opponent.currentHP)) * Weights.futureDiscount
    }

    /// Value of inflicting `ailment` on the opponent: 0 if it already has a
    /// status or its type is immune. Each ailment is priced by what it
    /// does in the engine: lost actions for sleep and full paralysis, the
    /// Speed drop and burn's Attack cut via ``stateChangeValue(fighter:opponent:before:typeChart:)``,
    /// and residual damage for burn and (bad) poison.
    static func statusValue(
        _ ailment: Status,
        isToxic: Bool,
        fighter: Combatant,
        opponent: Combatant,
        outlook: Outlook,
        typeChart: some TypeEffectivenessProviding
    ) -> Double {
        guard opponent.status == .none, !ailment.isImmune(typeNames: opponent.typeNames) else { return 0 }
        var statused = opponent
        statused.status = ailment
        var value = ailment == .sleep ? 0 : stateChangeValue(fighter: fighter, opponent: statused, before: outlook, typeChart: typeChart)

        let theirFuture = min(outlook.theirActions, Double(Weights.horizon + 1))
        let rounds = min(max(outlook.ourActions, outlook.theirActions), Double(Weights.horizon + 1)).rounded()
        let maxHP = Double(opponent.baseMaxHP)
        switch ailment {
        case .sleep:
            // Sleep lasts 1-3 turns, two on average.
            value += outlook.theirDamage * min(2, theirFuture)
        case .freeze:
            // A 20% thaw chance each turn: the opponent expects to lose
            // 0.8 + 0.64 + ... of its next actions.
            let lost = (0..<Int(theirFuture.rounded(.up))).reduce(0.0) { sum, k in sum + pow(0.8, Double(k + 1)) }
            value += outlook.theirDamage * lost
        case .paralysis:
            value += outlook.theirDamage * 0.25 * theirFuture * Weights.futureDiscount
        case .burn:
            value += maxHP / 16 * rounds * Weights.futureDiscount
        case .poison:
            let ticks = isToxic
                ? (1...max(1, Int(rounds))).reduce(0.0) { $0 + Double($1) / 16 }
                : rounds / 8
            value += maxHP * ticks * Weights.futureDiscount
        case .none:
            break
        }
        return min(value, Double(opponent.currentHP))
    }

    /// Rest heals up to the real level-50 HP and cures status, but the user then sleeps for two
    /// turns: worth the extra actions it buys minus those two.
    static func restValue(
        fighter: Combatant,
        opponent: Combatant,
        outlook: Outlook,
        typeChart: some TypeEffectivenessProviding
    ) -> Double {
        var rested = fighter
        rested.currentHP = min(rested.maxHP, rested.currentHP + rested.baseMaxHP)
        rested.status = .none
        let after = Outlook(fighter: rested, opponent: opponent, typeChart: typeChart)
        return (after.ourActions - outlook.ourActions - 2) * outlook.ourDamage * Weights.futureDiscount
    }
}
