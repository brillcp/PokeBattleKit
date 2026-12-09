import Foundation

/// An evolution that happens by levelling up: the species it becomes and
/// the level it takes (PokeAPI's `evolution_details[].min_level` with the
/// `level-up` trigger). Evolutions by stone, trade or friendship aren't
/// modelled.
public struct LevelEvolution: Codable, Hashable, Sendable {
    /// The PokeAPI name of the species it evolves into.
    public let species: String
    public let minLevel: Int

    public init(species: String, minLevel: Int) {
        self.species = species
        self.minLevel = minLevel
    }

    /// The evolution a Pokémon at `level` takes: the first of `options`
    /// whose level it has reached, or `nil`.
    public static func reached(at level: Int, among options: [LevelEvolution]) -> LevelEvolution? {
        options.first { $0.minLevel <= level }
    }
}
