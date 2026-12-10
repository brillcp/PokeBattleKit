import Foundation

/// Using items between battles, as from the bag in the games: healing,
/// cures and revives work; stat boosts and Poké Balls only in battle.
public extension BattleItem {
    /// Whether the item would do anything for `pokemon` outside battle:
    /// heal it or cure its status while it stands, or revive it once it
    /// has fainted.
    func canUseOutsideBattle(on pokemon: Combatant) -> Bool {
        effects.contains { effect in
            switch effect {
            case .heal, .cure, .revive: hasEffect(effect, on: pokemon)
            case .boost, .catchPokemon: false
            }
        }
    }

    /// Uses the item on `pokemon` outside battle. Returns whether it did
    /// anything; only then is the item used up.
    @discardableResult
    func useOutsideBattle(on pokemon: inout Combatant) -> Bool {
        guard canUseOutsideBattle(on: pokemon) else { return false }
        for effect in effects {
            switch effect {
            case .heal:
                pokemon.currentHP += healAmount(for: pokemon)
            case .cure(let statuses):
                guard !pokemon.isFainted, statuses.contains(pokemon.status) else { continue }
                pokemon.clearStatus()
            case .revive(let healing):
                guard pokemon.isFainted else { continue }
                pokemon.currentHP = min(pokemon.maxHP, healing.amount(for: pokemon))
                pokemon.clearStatus()
            case .boost, .catchPokemon:
                continue
            }
        }
        return true
    }
}

extension Combatant {
    /// No status, with its counters reset.
    mutating func clearStatus() {
        status = .none
        sleepTurns = 0
        toxicCounter = 0
    }
}
