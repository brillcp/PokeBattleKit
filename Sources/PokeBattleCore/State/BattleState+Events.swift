import Foundation

// MARK: - Playing events back

extension BattleState {
    /// Applies what `event` reports to this state: HP, statuses, stat
    /// stages, bags and item counts. The engine already did all of this to
    /// its own state; this is for a copy that follows along event by event,
    /// like a screen that updates as a turn plays out, or the guest in a
    /// battle between two devices, which has no engine.
    ///
    /// Events don't carry everything the engine tracks, so a few counters
    /// are approximate (sleep turns, Toxic's counter); sync to the engine's
    /// state after the turn where there is one.
    public mutating func apply(_ event: Event) {
        switch event {
        case .damaged(let side, let amount, _, _),
             .statusTick(let side, _, let amount),
             .recoil(let side, let amount):
            mutate(side) { $0.currentHP = max(0, $0.currentHP - amount) }
        case .healed(let side, let amount):
            mutate(side) { $0.currentHP = min($0.maxHP, $0.currentHP + amount) }
        case .statusApplied(let side, let status):
            mutate(side) {
                $0.status = status
                if status == .sleep { $0.sleepTurns = 2 }
            }
        case .statusCured(let side, _):
            mutate(side) {
                $0.status = .none
                $0.sleepTurns = 0
                $0.toxicCounter = 0
            }
        case .thawed(let side):
            mutate(side) { $0.status = .none }
        case .wokeUp(let side):
            mutate(side) {
                $0.status = .none
                $0.sleepTurns = 0
            }
        case .statChanged(let side, let stat, let delta):
            mutate(side) { $0.applyStage(stat, delta: delta) }
        case .ppSpent(let side, let moveName):
            mutate(side) { if let left = $0.ppLeft[moveName] { $0.ppLeft[moveName] = max(0, left - 1) } }
        case .ppRestored(let side, let moveName, let amount):
            mutate(side) { $0.restorePP(amount, to: moveName) }
        case .gettingPumped(let side):
            mutate(side) { $0.critStage += BattleItem.direHitStages }
        case .mistStarted(let side):
            mutate(side) { $0.mistTurns = BattleItem.mistTurns }
        case .mistEnded(let side):
            mutate(side) { $0.mistTurns = 0 }
        case .usedItem(let side, let itemName):
            let counts = BattleItem.named(itemName)?.countsTowardLimit ?? true
            if side == .player {
                playerBag.remove(itemName)
                if counts { playerItemsUsed += 1 }
            } else {
                opponentBag.remove(itemName)
                if counts { opponentItemsUsed += 1 }
            }
        case .used, .missed, .fullyParalyzed, .fastAsleep, .frozenSolid, .recharging, .lostFocus,
             .flinched, .failed, .hitCount, .fainted, .ended, .ballShook, .caught, .brokeFree,
             .statAtLimit, .protectedByMist:
            break
        }
    }
}

// MARK: - Private

private extension BattleState {
    mutating func mutate(_ side: Side, _ body: (inout Combatant) -> Void) {
        if side == .player {
            body(&player)
        } else {
            body(&opponent)
        }
    }
}
