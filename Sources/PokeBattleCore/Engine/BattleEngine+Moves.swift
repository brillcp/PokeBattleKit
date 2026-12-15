import Foundation

// MARK: - Moves

extension BattleEngine {
    /// Resolves one side's move. The checks run in a fixed order and most of
    /// them end the action early:
    ///
    /// 1. Flinch, if the opponent's flinching move hit first this round.
    /// 2. Recharge turn after a move like Hyper Beam (consumes the turn).
    /// 3. Focus Punch fails if its user was hit earlier this round.
    /// 4. Sleep counts down; the user acts on the turn it wakes up.
    /// 5. Paralysis: 25% chance to be fully paralyzed.
    /// 6. Rest and healing moves resolve without an accuracy check.
    /// 7. First-turn-only moves (Fake Out) fail after the first turn.
    /// 8. Accuracy roll.
    /// 9. Moves that need a poisoned or sleeping target fail without one.
    /// 10. Damage (once per hit), then recharge flag, drain/recoil, flinch,
    ///    ailment, stat changes.
    mutating func performAction(
        side: Side,
        move: some MoveData,
        events: inout [Event],
        round: inout Round,
        using generator: inout some RandomNumberGenerator
    ) {
        // The move as this Pokémon uses it (species rules like Ivy Cudgel's
        // type), so everything below sees the real type and effects. A move
        // with no PP left can't be used: Struggle instead, as in the games
        // once every move is out.
        let move = combatant(side).hasPP(for: move)
            ? move.resolved(for: combatant(side))
            : MoveSnapshot.struggle.resolved(for: combatant(side))
        let isFirstTurn = combatant(side).turnsActive == 0
        mutate(side) { $0.turnsActive += 1 }

        if round.flinched.contains(side) {
            events.append(.flinched(side))
            return
        }

        events.append(.used(side, moveName: move.displayName))
        // Used at the end to detect a move that did nothing at all.
        let baselineEventCount = events.count

        if combatant(side).mustRecharge {
            mutate(side) { $0.mustRecharge = false }
            events.append(.recharging(side))
            return
        }

        if move.name == "focus-punch", round.hit.contains(side) {
            events.append(.lostFocus(side))
            return
        }

        // A counter of N skips exactly N turns: while it's above 0 the turn is
        // lost and it counts down; the next attempt wakes up and acts. Sleep
        // moves roll 1-3 turns, and Rest's counter of 2 skips two turns.
        if combatant(side).status == .sleep {
            if combatant(side).sleepTurns > 0 {
                mutate(side) { $0.sleepTurns -= 1 }
                events.append(.fastAsleep(side))
                return
            }
            mutate(side) { $0.status = .none }
            events.append(.wokeUp(side))
        }

        // Frozen: a 20% chance each turn to thaw out and act.
        if combatant(side).status == .freeze {
            if Double.random(in: 0..<1, using: &generator) < 0.2 {
                mutate(side) { $0.status = .none }
                events.append(.thawed(side))
            } else {
                events.append(.frozenSolid(side))
                return
            }
        }

        if combatant(side).status == .paralysis, Double.random(in: 0..<1, using: &generator) < 0.25 {
            events.append(.fullyParalyzed(side))
            return
        }

        // Past everything that stops a Pokémon from acting, the move takes
        // its PP, as in the games: a miss or a failure still costs it.
        spendPP(on: move.name, side: side, events: &events)

        // Rest: heals what a full heal is in the games (the real level-50
        // HP, see `Combatant.baseMaxHP`), then sleep. Replaces any existing
        // status and still puts the user to sleep at full HP.
        if move.name == "rest" {
            let c = combatant(side)
            let healed = min(c.baseMaxHP, c.maxHP - c.currentHP)
            if healed > 0 {
                mutate(side) { $0.currentHP += healed }
                events.append(.healed(side, amount: healed))
            }
            mutate(side) { $0.status = .sleep; $0.sleepTurns = 2; $0.toxicCounter = 0 }
            events.append(.statusApplied(side, .sleep))
            return
        }

        // Healing moves restore `healing`% of the real level-50 HP, capped at
        // missing HP. Nothing else about the move (stat changes etc.) is
        // applied.
        if move.healing > 0 {
            let c = combatant(side)
            let amount = min(c.baseMaxHP * move.healing / 100, c.maxHP - c.currentHP)
            if amount > 0 {
                mutate(side) { $0.currentHP += amount }
                events.append(.healed(side, amount: amount))
            }
            return
        }

        if MoveClassification.firstTurnOnlyMoves.contains(move.name), !isFirstTurn {
            events.append(.failed(side))
            return
        }

        // PokeAPI reports `nil` accuracy for moves that never miss; the
        // rest hit by their accuracy times the accuracy and evasion stages.
        let accuracy = Self.hitChance(of: move, attacker: combatant(side), defender: combatant(side.opposite))
        guard Double.random(in: 0..<1, using: &generator) < accuracy else {
            events.append(.missed(side))
            return
        }

        // A zero-damage, zero-effectiveness `.damaged` event is the engine's
        // "it had no effect" signal to the UI.
        if MoveClassification.requiresPoisonedTarget.contains(move.name),
           combatant(side.opposite).status != .poison {
            events.append(.damaged(side.opposite, amount: 0, effectiveness: 0, crit: false))
            return
        }
        if MoveClassification.requiresSleepingTarget.contains(move.name),
           combatant(side.opposite).status != .sleep {
            events.append(.failed(side))
            return
        }

        var damageDealt = 0
        // Set when the target is immune to the move's type, so a damaging
        // move that "had no effect" can't still inflict its ailment.
        var moveHadNoEffect = false
        let context = TurnContext(
            attackerMovesFirst: !round.acted.contains(side.opposite),
            attackerWasHit: round.hit.contains(side),
            defenderWasHit: round.hit.contains(side.opposite)
        )
        if move.isDamage, move.damageClassKind != .status,
           let movePower = DamageCalculator.power(
               of: move, attacker: combatant(side), defender: combatant(side.opposite),
               context: context, using: &generator
           ) {
            let effectiveness: Double
            var anyCrit = false
            var landed = 0
            switch movePower {
            case .fixed(let amount):
                // Fixed damage ignores stats, STAB and type matchups, except
                // that a type immunity still blocks it (Seismic Toss on a
                // Ghost type).
                let typeMult = typeChart.multiplier(attacking: move.typeName, defenders: combatant(side.opposite).typeNames)
                effectiveness = typeMult == 0 ? 0 : 1
                damageDealt = typeMult == 0 ? 0 : min(amount, combatant(side.opposite).currentHP)
                mutate(side.opposite) { $0.currentHP = max(0, $0.currentHP - damageDealt) }
            case .power(let power):
                // Multi-hit moves roll their hit count up front (2-5 hits
                // land 2, 3, 4 or 5 times with 35/35/15/15% odds) and stop
                // early if the target faints. Each hit rolls its own crit
                // and damage, and escalating moves (Triple Axel) gain power
                // each hit.
                let hits = Self.rollHits(min: move.minHits, max: move.maxHits, using: &generator)
                let escalates = MoveClassification.escalatingMultiHitMoves.contains(move.name)
                var lastEffectiveness = 1.0
                for hit in 1...hits where !combatant(side.opposite).isFainted {
                    let result = DamageCalculator.computeDamage(
                        power: escalates ? power * hit : power,
                        move: move,
                        attacker: combatant(side),
                        defender: combatant(side.opposite),
                        typeChart: typeChart,
                        using: &generator
                    )
                    damageDealt += result.damage
                    lastEffectiveness = result.effectiveness
                    anyCrit = anyCrit || result.crit
                    mutate(side.opposite) { $0.currentHP = max(0, $0.currentHP - result.damage) }
                    if result.effectiveness == 0 { break }
                    landed += 1
                }
                effectiveness = lastEffectiveness
            }
            // The hits are reported as one `.damaged` event with the total
            // (crit if any hit was), followed by `.hitCount`, the way the
            // games show a single "It's super effective!" for the whole move.
            moveHadNoEffect = effectiveness == 0
            events.append(.damaged(side.opposite, amount: damageDealt, effectiveness: effectiveness, crit: anyCrit))
            if damageDealt > 0 { round.hit.insert(side.opposite) }
            if (move.maxHits ?? 1) > 1, landed > 0 {
                events.append(.hitCount(side.opposite, count: landed))
            }
            // A Fire-type hit thaws a frozen target.
            if damageDealt > 0, move.typeName == "fire", combatant(side.opposite).status == .freeze {
                mutate(side.opposite) { $0.status = .none }
                events.append(.thawed(side.opposite))
            }
        }

        // Only reached when the move hit, so a missed Hyper Beam doesn't
        // cost a recharge turn.
        if move.isRechargeMove { mutate(side) { $0.mustRecharge = true } }

        // PokeAPI's `drain` is a signed percentage of damage dealt: positive
        // heals the user (Giga Drain), negative is recoil (Double-Edge).
        // Either way at least 1 HP moves when any damage was dealt.
        if move.drain > 0, damageDealt > 0 {
            let healed = max(1, damageDealt * move.drain / 100)
            mutate(side) { $0.currentHP = min($0.maxHP, $0.currentHP + healed) }
            events.append(.healed(side, amount: healed))
        }

        // Negative `healing` on an attack is an HP cost of that share of the
        // user's real max HP (Struggle's quarter).
        if move.healing < 0, move.isDamage, damageDealt > 0 {
            let cost = max(1, combatant(side).baseMaxHP * -move.healing / 100)
            mutate(side) { $0.currentHP = max(0, $0.currentHP - cost) }
            events.append(.recoil(side, amount: cost))
        }

        if move.drain < 0, damageDealt > 0 {
            let recoilDmg = max(1, damageDealt * abs(move.drain) / 100)
            mutate(side) { $0.currentHP = max(0, $0.currentHP - recoilDmg) }
            events.append(.recoil(side, amount: recoilDmg))
        }

        // A flinch only matters if the target hasn't acted yet this round.
        if move.flinchChance > 0, damageDealt > 0, !round.acted.contains(side.opposite),
           Double.random(in: 0..<1, using: &generator) < Double(move.flinchChance) / 100.0 {
            round.flinched.insert(side.opposite)
        }

        // Ailments always target the opponent and only land on a healthy
        // target (no stacking or overwriting). They're blocked when:
        // - a damaging move had no effect (Body Slam into a Ghost type),
        // - a status move that respects type matchups hits an immune type
        //   (Thunder Wave into a Ground type), or
        // - the target's type can't have that status (Fire can't be burned).
        // PokeAPI reports an ailment chance of 0 for most status moves
        // (Thunder Wave), which here means "always"; a damaging move with a
        // chance of 0 never inflicts its ailment.
        let ailment = Status(ailment: move.ailment)
        if ailment != .none, move.ailmentChance > 0 || move.damageClassKind == .status {
            let chance = move.ailmentChance > 0 ? Double(move.ailmentChance) / 100.0 : 1.0
            let target: Side = side.opposite
            let targetTypes = combatant(target).typeNames
            let blockedByMoveType = moveHadNoEffect
                || (MoveClassification.respectsTypeImmunity.contains(move.name)
                    && typeChart.multiplier(attacking: move.typeName, defenders: targetTypes) == 0)
            if !blockedByMoveType, !ailment.isImmune(typeNames: targetTypes),
               combatant(target).status == .none, Double.random(in: 0..<1, using: &generator) < chance {
                mutate(target) {
                    $0.status = ailment
                    if ailment == .sleep { $0.sleepTurns = Int.random(in: 1...3, using: &generator) }
                    $0.toxicCounter = move.inflictsBadPoison ? 1 : 0
                }
                events.append(.statusApplied(target, ailment))
            }
        }

        // Stat changes. Status moves (Swords Dance, Growl) always apply them;
        // damaging moves apply them with `effectChance`% probability, or always
        // when PokeAPI gives no chance. Self-debuffing moves (Overheat, Close
        // Combat) always pay their drawback. A damaging move that had no
        // effect changes nothing. Who each change applies to comes from
        // ``MoveData/statChanges``; accuracy and evasion are skipped.
        let secondaryGate: Double = {
            guard move.damageClassKind != .status, let chance = move.effectChance else { return 1.0 }
            return Double(chance) / 100.0
        }()
        let triggersStatChange = !moveHadNoEffect
            && (move.hasSelfDebuff || Double.random(in: 0..<1, using: &generator) < secondaryGate)
        if triggersStatChange {
            // A status move (Growl) says so when it can't change a stat; a
            // damaging move's secondary change just doesn't happen, as in
            // the games.
            let isStatusMove = move.damageClassKind == .status
            var mistReported = false
            for change in move.statChanges {
                let target: Side = change.target == .user ? side : side.opposite
                if target != side, change.delta < 0, combatant(target).mistTurns > 0 {
                    if isStatusMove, !mistReported {
                        events.append(.protectedByMist(target))
                        mistReported = true
                    }
                    continue
                }
                var applied = 0
                mutate(target) { applied = $0.applyStage(change.stat, delta: change.delta) }
                if applied != 0 {
                    events.append(.statChanged(target, stat: change.stat, delta: applied))
                } else if isStatusMove {
                    events.append(.statAtLimit(target, stat: change.stat, rising: change.delta > 0))
                }
            }
        }

        // Nothing happened (e.g. a status move into an already-statused
        // target): emit the "no effect" event so the UI always has a result
        // to show after `.used`. Spending PP doesn't count as a result.
        if !events[baselineEventCount...].contains(where: \.isResult) {
            events.append(.damaged(side.opposite, amount: 0, effectiveness: 0, crit: false))
        }
    }
}

extension BattleEngine {
    /// Takes one PP from `side`'s `moveName`, if it's used up at all, and
    /// reports it with ``Event/ppSpent(_:moveName:)``.
    mutating func spendPP(on moveName: String, side: Side, events: inout [Event]) {
        guard let left = combatant(side).ppLeft[moveName], left > 0 else { return }
        mutate(side) { $0.ppLeft[moveName] = left - 1 }
        events.append(.ppSpent(side, moveName: moveName))
    }
}
