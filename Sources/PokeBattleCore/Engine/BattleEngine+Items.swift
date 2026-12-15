import Foundation

// MARK: - Items

extension BattleEngine {
    /// Uses `item` from `side`'s bag. See
    /// ``resolveRound(player:opponent:using:)`` for the rules; whether the
    /// item can be used at all is ``BattleState/canUse(_:by:)``.
    mutating func useItem(
        _ item: BattleItem,
        on moveName: String?,
        side: Side,
        events: inout [Event],
        round: inout Round,
        using generator: inout some RandomNumberGenerator
    ) {
        // As it was before this turn, for the Quick and Timer Balls.
        let user = combatant(side)
        mutate(side) { $0.turnsActive += 1 }

        // The recharge turn can't be traded for an item.
        if user.mustRecharge {
            mutate(side) { $0.mustRecharge = false }
            events.append(.recharging(side))
            return
        }

        // Not in the bag, past the limit, nothing to do, or no move picked
        // for an item used on one: the item isn't used.
        guard !item.targetsMove || moveName != nil,
              state.canUse(item, by: side, moveName: moveName),
              removeFromBag(item.name, side: side) else {
            events.append(.failed(side))
            return
        }
        if item.countsTowardLimit {
            if side == .player { state.playerItemsUsed += 1 } else { state.opponentItemsUsed += 1 }
        }
        events.append(.usedItem(side, itemName: item.name))

        for effect in item.effects {
            apply(effect, of: item, on: moveName, side: side, user: user, events: &events, round: &round, using: &generator)
        }
    }

    /// One of an item's effects. Healing, cures and boosts act on `side`;
    /// a catch acts on its opponent.
    mutating func apply(
        _ effect: BattleItem.Effect,
        of item: BattleItem,
        on moveName: String?,
        side: Side,
        user: Combatant,
        events: inout [Event],
        round: inout Round,
        using generator: inout some RandomNumberGenerator
    ) {
        switch effect {
        case .heal:
            let healed = item.healAmount(for: combatant(side))
            guard healed > 0 else { return }
            mutate(side) { $0.currentHP += healed }
            events.append(.healed(side, amount: healed))
        case .cure(let statuses):
            let status = combatant(side).status
            guard status != .none, statuses.contains(status) else { return }
            mutate(side) {
                $0.status = .none
                $0.sleepTurns = 0
                $0.toxicCounter = 0
            }
            events.append(.statusCured(side, status))
        case .boost(let stat, let stages):
            var applied = 0
            mutate(side) { applied = $0.applyStage(stat, delta: stages) }
            guard applied != 0 else { return }
            events.append(.statChanged(side, stat: stat, delta: applied))
        case .critBoost(let stages):
            guard combatant(side).critStage == 0 else { return }
            mutate(side) { $0.critStage += stages }
            events.append(.gettingPumped(side))
        case .mist(let turns):
            guard combatant(side).mistTurns == 0 else { return }
            mutate(side) { $0.mistTurns = turns }
            events.append(.mistStarted(side))
        case .restorePP(let restore):
            for name in BattleItem.movesToRestore(restore, on: combatant(side), moveName: moveName) {
                var restored = 0
                mutate(side) { restored = $0.restorePP(restore.amount, to: name) }
                if restored > 0 { events.append(.ppRestored(side, moveName: name, amount: restored)) }
            }
        case .catchPokemon(let bonus):
            rollCatch(bonus, thrower: user, side: side, events: &events, round: &round, using: &generator)
        case .revive:
            // Never reached: a fainted user has already lost, so
            // `canUse` turns a revive down in battle.
            break
        }
    }

    /// Takes one `name` out of `side`'s bag; `false` if it had none.
    mutating func removeFromBag(_ name: String, side: Side) -> Bool {
        side == .player ? state.playerBag.remove(name) : state.opponentBag.remove(name)
    }
}
