import Foundation
import PokeBattleCore

/// AI for items: when an AI side with a bag uses an item instead of a
/// move.
///
/// Each turn, call ``pick(for:in:knownMoves:typeChart:using:)`` first; when
/// it returns `nil`, choose a move as usual with ``MoveStrategy``.
public enum ItemStrategy {

    /// The item `side` should use this turn, or `nil` to use a move. Only
    /// items for its own Pokémon that ``BattleState/canUse(_:by:)`` allows
    /// are considered; the AI never throws a Poké Ball.
    ///
    /// In order:
    /// 1. **Finish it.** No item when the attacker can surely KO this turn
    ///    without being KO'd first.
    /// 2. **Survive.** When the defender can KO the attacker this turn, or
    ///    the attacker's HP is 35% or less, heal, but only with an item that leaves it able to take the
    ///    defender's best hit. The smallest heal that brings it back above
    ///    60% (and above twice that hit), otherwise the biggest.
    /// 3. **Cure.** Sleep, freeze and paralysis always; burn when the
    ///    attacker hits physically or is below half HP; poison when it's
    ///    Toxic or the attacker is below half HP. The narrowest item that
    ///    cures it.
    /// 4. **Set up.** On its first two turns, healthy (70%+) and not under
    ///    threat of a KO: X Speed when slower, otherwise the booster for its
    ///    attacking stat, each up to +2.
    ///
    /// The AI follows through 85% of the time, so it sometimes keeps
    /// attacking instead.
    ///
    /// - Parameter knownMoves: The opponent's moves the AI has seen, so it
    ///   judges threats like a player would; `nil` to know them all.
    public static func pick(
        for side: Side,
        in state: BattleState,
        knownMoves: Set<String>? = nil,
        typeChart: some TypeEffectivenessProviding,
        using generator: inout some RandomNumberGenerator
    ) -> BattleItem? {
        let items = state.bag(for: side).items.filter { $0.target == .user && state.canUse($0, by: side) }
        guard !items.isEmpty else { return nil }
        let attacker = state.combatant(side)
        let opponent = state.combatant(side.opposite)
        let defender = knownMoves.map { opponent.knowing(onlyMoves: $0) } ?? opponent

        let outlook = MoveScoring.Outlook(fighter: attacker, opponent: defender, typeChart: typeChart)
        let ours = MoveScoring.best(attacker: attacker, defender: defender, typeChart: typeChart)
        let surelyKOs = Double(ours.maxDamage) * 0.85 >= Double(defender.currentHP) && ours.accuracy >= 1
        if surelyKOs, outlook.weMoveFirst || !outlook.isThreatened { return nil }

        guard let choice = heal(attacker: attacker, items: items, outlook: outlook)
                ?? cure(attacker: attacker, defender: defender, items: items, typeChart: typeChart)
                ?? setUp(attacker: attacker, items: items, outlook: outlook)
        else { return nil }

        guard Double.random(in: 0..<1, using: &generator) < followThrough else { return nil }
        return choice
    }

    /// ``pick(for:in:knownMoves:typeChart:using:)`` with the system random
    /// number generator.
    public static func pick(
        for side: Side,
        in state: BattleState,
        knownMoves: Set<String>? = nil,
        typeChart: some TypeEffectivenessProviding
    ) -> BattleItem? {
        var generator = SystemRandomNumberGenerator()
        return pick(for: side, in: state, knownMoves: knownMoves, typeChart: typeChart, using: &generator)
    }
}

// MARK: - Private

private extension ItemStrategy {
    /// How often the AI uses the item it settles on.
    static let followThrough = 0.85
    /// The HP share at or below which it heals even when not threatened.
    static let healThreshold = 0.35

    static func attackBooster(for fighter: Combatant) -> String {
        let attacks = fighter.moves.filter { $0.isDamage && $0.damageClassKind != .status }
        let physical = attacks.filter { $0.damageClassKind == .physical }.count
        let special = attacks.count - physical
        if physical != special { return physical > special ? "x-attack" : "x-sp-atk" }
        return fighter.attack >= fighter.specialAttack ? "x-attack" : "x-sp-atk"
    }

    static func heal(
        attacker: Combatant,
        items: [BattleItem],
        outlook: MoveScoring.Outlook
    ) -> BattleItem? {
        let hpFraction = Double(attacker.currentHP) / Double(max(1, attacker.maxHP))
        guard outlook.isThreatened || hpFraction <= healThreshold else { return nil }

        let heals = items
            .map { ($0, $0.healAmount(for: attacker)) }
            .filter { $0.1 > 0 && attacker.currentHP + $0.1 > outlook.theirMaxDamage }
            .sorted { $0.1 < $1.1 }
        let target = max(Int(Double(attacker.maxHP) * 0.6), outlook.theirMaxDamage * 2)
        return (heals.first { attacker.currentHP + $0.1 >= target } ?? heals.last)?.0
    }

    static func cure(
        attacker: Combatant,
        defender: Combatant,
        items: [BattleItem],
        typeChart: some TypeEffectivenessProviding
    ) -> BattleItem? {
        let belowHalf = attacker.currentHP * 2 < attacker.maxHP
        let worthCuring: Bool
        switch attacker.status {
        case .none:
            return nil
        case .sleep:
            worthCuring = attacker.sleepTurns > 0
        case .freeze, .paralysis:
            worthCuring = true
        case .burn:
            let strongest = MoveStrategy.strongestAttack(
                attacker: attacker, defender: defender, moves: attacker.moves, typeChart: typeChart
            )
            worthCuring = belowHalf || strongest?.damageClassKind == .physical
        case .poison:
            worthCuring = belowHalf || attacker.isBadlyPoisoned
        }
        guard worthCuring else { return nil }
        // Narrowest first: a single cure, then a cure-all, then one that
        // also heals.
        return items
            .filter { $0.cures.contains(attacker.status) }
            .min { breadth(of: $0) < breadth(of: $1) }
    }

    static func breadth(of item: BattleItem) -> Int {
        (item.heals ? 2 : 0) + (item.cures.count > 1 ? 1 : 0)
    }

    static func setUp(attacker: Combatant, items: [BattleItem], outlook: MoveScoring.Outlook) -> BattleItem? {
        let hpFraction = Double(attacker.currentHP) / Double(max(1, attacker.maxHP))
        guard attacker.turnsActive < 2, hpFraction >= 0.7, !outlook.isThreatened, outlook.ourActions >= 3 else {
            return nil
        }
        let attackStat = attackBooster(for: attacker) == "x-attack" ? "attack" : "special-attack"
        let wanted = outlook.weMoveFirst || outlook.speedTie ? [attackStat] : ["speed", attackStat]
        for stat in wanted where attacker.stage(for: stat) < 2 {
            let booster = items.first { item in
                !item.heals && item.boostedStats == [stat]
            }
            if let booster { return booster }
        }
        return nil
    }
}
