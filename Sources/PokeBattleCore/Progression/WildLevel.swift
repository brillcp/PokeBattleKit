import Foundation

/// The level a wild Pokémon is met at, from its species alone, never from
/// the player's Pokémon. Species levels stand in for the main games'
/// routes: first stages are the early areas, evolved and legendary species
/// the late game.
public enum WildLevel {
    /// Where a species stands in its evolution line.
    public enum Stage: Codable, Hashable, Sendable {
        /// The first stage of a line that evolves further (Pidgey, Caterpie).
        case firstOfLine
        /// Reached by levelling up at `level` (Ivysaur at 16).
        case evolvesAt(level: Int)
        /// Reached another way (stone, trade, friendship). `previousLevel` is
        /// the level of the stage before it, when that one was reached by
        /// level (Haunter at 25, before Gengar).
        case evolvesOtherwise(previousLevel: Int?)
        /// Not part of an evolution line (Snorlax, Lapras).
        case noLine
    }

    /// Legendary and mythical Pokémon.
    public static let legendaryRange = 50...70
    /// First stages of evolution lines.
    public static let firstStageRange = 2...8
    /// How far above its evolution level a species is met.
    public static let evolvedSpread = 8

    /// The levels a wild Pokémon of a species is met at.
    ///
    /// - Legendary or mythical: ``legendaryRange``.
    /// - First stage: ``firstStageRange``.
    /// - Reached at an evolution level: that level to ``evolvedSpread`` above it.
    /// - Otherwise: around a level from its base stat total (higher totals
    ///   later in the game), and for an evolved species at least 5 above the
    ///   stage before it.
    public static func range(stage: Stage, baseStatTotal: Int, isLegendary: Bool) -> ClosedRange<Int> {
        if isLegendary { return legendaryRange }
        switch stage {
        case .firstOfLine:
            return firstStageRange
        case .evolvesAt(let level):
            let low = min(GrowthRate.maxLevel, max(1, level))
            return low...min(GrowthRate.maxLevel, low + evolvedSpread)
        case .evolvesOtherwise(let previousLevel):
            let byStats = statsRange(baseStatTotal)
            guard let previousLevel else { return byStats }
            let low = min(GrowthRate.maxLevel, max(byStats.lowerBound, previousLevel + 5))
            return low...min(GrowthRate.maxLevel, max(byStats.upperBound, low + evolvedSpread))
        case .noLine:
            return statsRange(baseStatTotal)
        }
    }

    /// A level picked at random in `range`.
    public static func roll(in range: ClosedRange<Int>, using generator: inout some RandomNumberGenerator) -> Int {
        Int.random(in: range, using: &generator)
    }

    /// Centred on (total − 250) / 10, kept within 6...50, 4 either side.
    static func statsRange(_ baseStatTotal: Int) -> ClosedRange<Int> {
        let centre = min(50, max(6, (baseStatTotal - 250) / 10))
        return (centre - 4)...(centre + 4)
    }
}
