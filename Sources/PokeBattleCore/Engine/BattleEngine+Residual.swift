import Foundation

// MARK: - End of round

extension BattleEngine {
    /// End-of-round residual damage, as fractions of the real level-50 HP
    /// (`Combatant.baseMaxHP`). Toxic deals `toxicCounter`/16
    /// and then escalates, up to 15/16. Never brings HP below 0.
    mutating func applyStatusTick(side: Side, events: inout [Event]) {
        let c = combatant(side)
        guard !c.isFainted else { return }
        switch c.status {
        case .burn:
            let damage = max(1, c.baseMaxHP / 16)
            mutate(side) { $0.currentHP = max(0, $0.currentHP - damage) }
            events.append(.statusTick(side, .burn, amount: damage))
        case .poison:
            let damage = c.isBadlyPoisoned
                ? max(1, c.baseMaxHP * c.toxicCounter / 16)
                : max(1, c.baseMaxHP / 8)
            mutate(side) {
                $0.currentHP = max(0, $0.currentHP - damage)
                if $0.toxicCounter > 0 { $0.toxicCounter = min(15, $0.toxicCounter + 1) }
            }
            events.append(.statusTick(side, .poison, amount: damage))
        case .paralysis, .sleep, .freeze, .none:
            break
        }
    }
}
