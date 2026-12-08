import Foundation

// Decodable mirrors of the PokeAPI JSON the battle catalogue is built from.
// The kit does no networking: fetch `/move/{name}` and `/type/{name}` with
// your own client, decode them with `.convertFromSnakeCase` (so
// `damage_class` maps to `damageClass` and so on), and build the catalogue
// with ``Move/init(pokeAPI:)`` and ``TypeChart/init(pokeAPI:)``. Payload
// fields not declared here are ignored.

/// A PokeAPI `/move/{name}` response.
public struct PokeAPIMove: Decodable, Sendable {
    let name: String
    let power: Int?
    let accuracy: Int?
    let pp: Int?
    let priority: Int
    let damageClass: PokeAPIReference
    let type: PokeAPIReference
    let meta: Meta?
    let statChanges: [StatChange]
    let effectChance: Int?
    /// Who the move targets ("user", "selected-pokemon", ...).
    let target: PokeAPIReference?

    /// Optional in PokeAPI (absent for some moves); ``Move`` falls back to
    /// neutral defaults when it's missing.
    struct Meta: Decodable, Sendable {
        let ailment: PokeAPIReference
        let ailmentChance: Int
        let drain: Int
        let healing: Int
        let category: PokeAPIReference
        /// Hit range for multi-hit moves; `nil` for single-hit moves.
        let minHits: Int?
        let maxHits: Int?
        let critRate: Int?
        let flinchChance: Int?
    }

    struct StatChange: Decodable, Sendable {
        let change: Int
        let stat: PokeAPIReference
    }
}

/// A PokeAPI `/type/{name}` response.
public struct PokeAPIType: Decodable, Sendable {
    /// The type's API name ("fire", "water", ...).
    public let name: String
    let damageRelations: DamageRelations

    /// Only the `*DamageTo` lists feed ``TypeChart``: the `*DamageFrom`
    /// lists are the same data seen from the defender.
    struct DamageRelations: Decodable, Sendable {
        let doubleDamageTo: [PokeAPIReference]
        let halfDamageTo: [PokeAPIReference]
        let noDamageTo: [PokeAPIReference]
    }
}

/// A `{ "name": "..." }` reference in PokeAPI.
struct PokeAPIReference: Decodable, Sendable {
    let name: String
}
