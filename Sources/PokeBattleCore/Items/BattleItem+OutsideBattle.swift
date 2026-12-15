import Foundation

/// Using items between battles, as from the bag in the games: healing,
/// cures, revives and PP work; stat boosts, Dire Hit, Guard Spec and Poké
/// Balls only in battle.
public extension BattleItem {
    /// Whether the item would do anything for `pokemon` outside battle:
    /// heal it, cure its status or restore PP while it stands (PP to
    /// `moveName`, for an item used on one move; to any move before one is
    /// picked), or revive it once it has fainted.
    func canUseOutsideBattle(on pokemon: Combatant, moveName: String? = nil) -> Bool {
        effects.contains { effect in
            switch effect {
            case .heal, .cure, .revive, .restorePP: hasEffect(effect, on: pokemon, moveName: moveName)
            case .boost, .catchPokemon, .critBoost, .mist: false
            }
        }
    }

    /// Uses the item on `pokemon` outside battle (on its `moveName`, for an
    /// item used on one move). Returns whether it did anything; only then
    /// is the item used up.
    @discardableResult
    func useOutsideBattle(on pokemon: inout Combatant, moveName: String? = nil) -> Bool {
        guard !targetsMove || moveName != nil, canUseOutsideBattle(on: pokemon, moveName: moveName) else { return false }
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
            case .restorePP(let restore):
                for name in Self.movesToRestore(restore, on: pokemon, moveName: moveName) {
                    pokemon.restorePP(restore.amount, to: name)
                }
            case .boost, .catchPokemon, .critBoost, .mist:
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
